import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/sessions/application/session_service.dart';
import 'package:semester_os/features/sessions/domain/session_state_machine.dart';
import 'package:semester_os/features/sessions/domain/session_timing.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';
import '../../support/session_support.dart';

void main() {
  late PlanHarness h;
  late RecordingAttention attention;
  late SessionService service;
  late String taskA;
  late String taskB;

  Future<void> boot({PlanHarness? harness}) async {
    h = harness ?? PlanHarness();
    attention = RecordingAttention();
    service = sessionServiceFor(h, attention);
    taskA = (await h.addTask('Essay', estimate: 600)).id;
    taskB = (await h.addTask('Problem set', estimate: 600)).id;
    h.setLocalNow('2026-10-14', 10);
  }

  setUp(boot);

  // A planned session at [hour]:[minute] local (Manila) on 2026-10-14.
  Future<StudySession> planned(
    String task, {
    int hour = 10,
    int minute = 0,
    int minutes = 60,
  }) => h.addSession(task, '2026-10-14', hour, minute, minutes: minutes);

  Future<StudySession> reload(String id) async => (await h.sessions.find(id))!;

  Future<StudySession> start(String id) async =>
      (await service.start(id) as SessionStarted).session;

  group('start, pause, resume, complete', () {
    test(
      'start makes it active, stamps startedAt and starts the segment',
      () async {
        final s = await planned(taskA);
        final started = await start(s.id);
        expect(started.status, SessionStatus.active);
        expect(started.startedAt, h.now);
        expect(started.segmentStartedAt, h.now);
        expect(started.accumulatedSeconds, 0);
        expect(await h.sessions.live(), isNotNull);
      },
    );

    test(
      'the first start turns the task In progress, in the same step',
      () async {
        expect((await h.tasks.find(taskA))!.status, TaskStatus.incomplete);
        final s = await planned(taskA);
        await start(s.id);
        expect((await h.tasks.find(taskA))!.status, TaskStatus.inProgress);
        // Another task is untouched.
        expect((await h.tasks.find(taskB))!.status, TaskStatus.incomplete);
      },
    );

    test(
      'a start refused by the state machine does not touch the task',
      () async {
        final s = await planned(taskA);
        await service.skip(s.id);
        await expectLater(
          service.start(s.id),
          throwsA(isA<SessionTransitionFailure>()),
        );
        expect((await h.tasks.find(taskA))!.status, TaskStatus.incomplete);
      },
    );

    test(
      'pause adds the segment to the saved seconds, resume starts a new one',
      () async {
        final s = await planned(taskA);
        await start(s.id);
        h.advance(const Duration(minutes: 12, seconds: 5));
        final paused = await service.pause(s.id);
        expect(paused.status, SessionStatus.paused);
        expect(paused.accumulatedSeconds, 12 * 60 + 5);
        expect(paused.segmentStartedAt, isNull);

        h.advance(const Duration(minutes: 30));
        expect(
          elapsedSeconds(await reload(s.id), h.now.millisecondsSinceEpoch),
          12 * 60 + 5,
          reason: 'a paused session does not run',
        );
        final resumed = await service.resume(s.id);
        expect(resumed.status, SessionStatus.active);
        expect(resumed.segmentStartedAt, h.now);
        expect(resumed.startedAt, paused.startedAt);
      },
    );

    test('complete records the elapsed minutes by default', () async {
      final s = await planned(taskA);
      await start(s.id);
      h.advance(const Duration(minutes: 47, seconds: 40));
      final out = await service.complete(s.id) as SessionFinished;
      expect(out.session.status, SessionStatus.completed);
      expect(out.session.actualMinutes, 48);
      expect(out.session.endedAt, h.now);
      expect(out.session.segmentStartedAt, isNull);
      expect(await h.sessions.live(), isNull);
    });

    test('complete with 0 minutes records 0 and tracks nothing', () async {
      final s = await planned(taskA);
      await start(s.id);
      h.advance(const Duration(minutes: 20));
      final out =
          await service.complete(s.id, actualMinutes: 0) as SessionFinished;
      expect(out.session.actualMinutes, 0);
      expect(out.session.accumulatedSeconds, 20 * 60, reason: 'real time kept');
      final item = (await h.tasks.listAll()).firstWhere(
        (i) => i.task.id == taskA,
      );
      expect(item.trackedMinutes, 0);
    });

    test('complete with custom minutes records exactly them', () async {
      final s = await planned(taskA);
      await start(s.id);
      h.advance(const Duration(minutes: 20));
      final out =
          await service.complete(s.id, actualMinutes: 75) as SessionFinished;
      expect(out.session.actualMinutes, 75);
      final item = (await h.tasks.listAll()).firstWhere(
        (i) => i.task.id == taskA,
      );
      expect(item.trackedMinutes, 75);
    });

    test(
      'minutes outside 0..${AppLimits.actualMinutesMax} are refused, nothing changes',
      () async {
        final s = await planned(taskA);
        await start(s.id);
        final before = await fullDump(h.db);
        for (final bad in [-1, AppLimits.actualMinutesMax + 1]) {
          await expectLater(
            service.complete(s.id, actualMinutes: bad),
            throwsA(isA<InvalidInputFailure>()),
          );
          await expectLater(
            service.skip(s.id, studiedMinutes: bad),
            throwsA(isA<InvalidInputFailure>()),
          );
        }
        expect(await fullDump(h.db), before);
        expect(attention.reasons, isEmpty);
      },
    );

    test('the boundary values 0 and the maximum are accepted', () async {
      final s = await planned(taskA);
      await start(s.id);
      final out = await service.complete(
        s.id,
        actualMinutes: AppLimits.actualMinutesMax,
      ) as SessionFinished;
      expect(out.session.actualMinutes, AppLimits.actualMinutesMax);
    });
  });

  group('complete on a parked session', () {
    // A runs 15 minutes, then B starts with "Pause and switch" and is stopped
    // again so the one live session is free.
    Future<StudySession> parkA() async {
      final a = await planned(taskA, hour: 10, minutes: 60);
      final b = await planned(taskB, hour: 11);
      await start(a.id);
      h.advance(const Duration(minutes: 15));
      await service.start(b.id, switchMode: SwitchMode.park);
      return reload(a.id);
    }

    test(
      'completes it: seconds and startedAt kept, minutes from the seconds',
      () async {
        final parked = await parkA();
        expect(parked.isParked, isTrue);
        h.advance(const Duration(minutes: 5));
        final out = await service.complete(parked.id) as SessionFinished;
        final done = await reload(parked.id);
        expect(out.session.id, parked.id);
        expect(done.status, SessionStatus.completed);
        expect(done.accumulatedSeconds, 15 * 60);
        expect(done.startedAt, parked.startedAt);
        expect(done.actualMinutes, 15);
        expect(done.endedAt, h.now);
        expect(done.segmentStartedAt, isNull);
      },
    );

    test('past its planned end it completes the same way', () async {
      final parked = await parkA();
      h.advance(const Duration(days: 2));
      final out = await service.complete(
        parked.id,
        actualMinutes: 20,
      ) as SessionFinished;
      expect(out.session.status, SessionStatus.completed);
      expect(out.session.actualMinutes, 20, reason: 'an explicit value wins');
      expect(out.session.accumulatedSeconds, 15 * 60);
      expect(out.session.endedAt, h.now);
      expect(out.session.startedAt, parked.startedAt);
    });

    test('the long-running guard does not ask for a parked session', () async {
      final parked = await parkA();
      h.advance(const Duration(days: 2));
      expect(await service.complete(parked.id), isA<SessionFinished>());
    });

    test(
      'the significant-difference check works as for a paused one',
      () async {
        // 15 of 60 planned minutes: far off, so the banner is raised.
        final parked = await parkA();
        final out = await service.complete(parked.id) as SessionFinished;
        expect(out.significantDifference, isTrue);
        expect(attention.kinds, [AttentionKind.effortDifference]);
      },
    );

    test('a parked session close to its plan raises nothing', () async {
      final a = await planned(taskA, hour: 10, minutes: 20);
      final b = await planned(taskB, hour: 11);
      await start(a.id);
      h.advance(const Duration(minutes: 20));
      await service.start(b.id, switchMode: SwitchMode.park);
      final out = await service.complete(a.id) as SessionFinished;
      expect(out.significantDifference, isFalse);
      expect(attention.reasons, isEmpty);
    });

    test(
      'another session can start afterwards (the live slot is free)',
      () async {
        final parked = await parkA();
        // B is the live one; finish it, complete A, then start a third.
        final live = (await h.sessions.live())!;
        await service.complete(live.id, actualMinutes: 5);
        await service.complete(parked.id);
        expect(await h.sessions.live(), isNull);
        final c = await planned(taskA, hour: 14);
        expect(await service.start(c.id), isA<SessionStarted>());
        expect((await h.sessions.live())!.id, c.id);
      },
    );
  });

  group('skip', () {
    test(
      "\"Didn't start\" records 0 minutes and raises the banner once",
      () async {
        final s = await planned(taskA);
        final out = await service.skip(s.id);
        expect(out.session.status, SessionStatus.skipped);
        expect(out.session.actualMinutes, 0);
        expect(out.session.startedAt, isNull);
        expect(out.session.endedAt, h.now);
        expect(attention.kinds, [AttentionKind.sessionSkipped]);
        expect(out.significantDifference, isFalse);
      },
    );

    test(
      '"Studied some" records the minutes and counts as tracked time',
      () async {
        final s = await planned(taskA);
        await start(s.id);
        h.advance(const Duration(minutes: 25));
        final out = await service.skip(s.id, studiedMinutes: 20);
        expect(out.session.actualMinutes, 20);
        expect(out.session.status, SessionStatus.skipped);
        final item = (await h.tasks.listAll()).firstWhere(
          (i) => i.task.id == taskA,
        );
        expect(item.trackedMinutes, 20);
        expect(await h.sessions.live(), isNull);
      },
    );

    test('skipping a paused session works', () async {
      final s = await planned(taskA);
      await start(s.id);
      await service.pause(s.id);
      final out = await service.skip(s.id);
      expect(out.session.status, SessionStatus.skipped);
    });
  });

  group('invalid transitions', () {
    test(
      'every illegal action is SEM-SESSION-005 and changes nothing',
      () async {
        final done = await planned(taskA, hour: 8);
        await start(done.id);
        await service.complete(done.id, actualMinutes: 60);
        final skipped = await planned(taskA, hour: 9);
        await service.skip(skipped.id);
        final fresh = await planned(taskA, hour: 12);
        final running = await planned(taskB, hour: 14);
        await start(running.id);

        final before = await fullDump(h.db);
        final attempts = <String, Future<Object?> Function()>{
          'complete a completed': () =>
              service.complete(done.id, actualMinutes: 1),
          'skip a completed': () => service.skip(done.id),
          'pause a completed': () => service.pause(done.id),
          'resume a completed': () => service.resume(done.id),
          'start a completed': () => service.start(done.id),
          'start a skipped': () => service.start(skipped.id),
          'resume a skipped': () => service.resume(skipped.id),
          'complete a skipped': () =>
              service.complete(skipped.id, actualMinutes: 1),
          'pause a planned': () => service.pause(fresh.id),
          'resume a planned': () => service.resume(fresh.id),
          'complete a planned': () =>
              service.complete(fresh.id, actualMinutes: 1),
          'resume a running': () => service.resume(running.id),
          'start the running one': () => service.start(running.id),
        };
        for (final entry in attempts.entries) {
          await expectLater(
            entry.value(),
            throwsA(
              isA<SessionTransitionFailure>().having(
                (f) => f.code,
                'code',
                'SEM-SESSION-005',
              ),
            ),
            reason: entry.key,
          );
        }
        expect(await fullDump(h.db), before, reason: 'nothing was written');
        expect(attention.reasons.map((r) => r.kind), [
          AttentionKind.sessionSkipped,
        ]);
      },
    );

    test('a missing or deleted session is NotFound', () async {
      await expectLater(service.pause('nope'), throwsA(isA<NotFoundFailure>()));
      final s = await planned(taskA);
      await h.tasks.delete(taskA);
      await expectLater(service.start(s.id), throwsA(isA<NotFoundFailure>()));
    });
  });

  group('one live session', () {
    test('the service answers a second start with a switch prompt and writes nothing', () async {
      final a = await planned(taskA, hour: 10);
      final b = await planned(taskB, hour: 11);
      await start(a.id);
      h.advance(const Duration(minutes: 3));
      final before = await fullDump(h.db);

      final out = await service.start(b.id);
      expect(out, isA<SwitchNeeded>());
      final needed = out as SwitchNeeded;
      expect(needed.current.id, a.id);
      expect(needed.currentTaskTitle, 'Essay');
      expect(await fullDump(h.db), before);
    });

    test('the repository refuses it too (SEM-SESSION-001)', () async {
      final a = await planned(taskA, hour: 10);
      final b = await planned(taskB, hour: 11);
      await start(a.id);
      await expectLater(
        h.sessions.start(b.id),
        throwsA(
          isA<LiveSessionExistsFailure>()
              .having((f) => f.code, 'code', 'SEM-SESSION-001')
              .having((f) => f.liveSessionId, 'live', a.id),
        ),
      );
    });

    test(
      'and the index refuses a raw write (no code path can bypass it)',
      () async {
        final a = await planned(taskA, hour: 10);
        final b = await planned(taskB, hour: 11);
        await start(a.id);
        await expectLater(
          h.db.customUpdate(
            "UPDATE study_sessions SET status = 'paused' WHERE id = ?",
            variables: [Variable.withString(b.id)],
          ),
          throwsA(anything),
        );
        expect((await reload(b.id)).status, SessionStatus.planned);
      },
    );

    test('a paused session is live too: starting another asks first', () async {
      final a = await planned(taskA, hour: 10);
      final b = await planned(taskB, hour: 11);
      await start(a.id);
      await service.pause(a.id);
      expect(await service.start(b.id), isA<SwitchNeeded>());
    });

    test(
      '"Pause and switch" parks the current session and starts the other',
      () async {
        final a = await planned(taskA, hour: 10);
        final b = await planned(taskB, hour: 11);
        await start(a.id);
        h.advance(const Duration(minutes: 15));
        final out = await service.start(
          b.id,
          switchMode: SwitchMode.park,
        ) as SessionStarted;
        expect(out.session.id, b.id);
        expect(out.session.status, SessionStatus.active);

        final parked = await reload(a.id);
        expect(parked.status, SessionStatus.planned);
        expect(parked.isParked, isTrue);
        expect(parked.isPinned, isTrue, reason: 'the plan never moves it');
        expect(parked.accumulatedSeconds, 15 * 60);
        expect(parked.startedAt, isNotNull);
        expect((await h.sessions.live())!.id, b.id);
        // Never shown as Missed, even long after its planned end.
        expect(
          isMissed(
            parked,
            h.now.add(const Duration(days: 2)).millisecondsSinceEpoch,
          ),
          isFalse,
        );
      },
    );

    test('a parked session continues where it stopped', () async {
      final a = await planned(taskA, hour: 10);
      final b = await planned(taskB, hour: 11);
      final firstStart = (await start(a.id)).startedAt;
      h.advance(const Duration(minutes: 15));
      await service.start(b.id, switchMode: SwitchMode.park);
      h.advance(const Duration(minutes: 20));
      await service.start(a.id, switchMode: SwitchMode.park);
      h.advance(const Duration(minutes: 5));

      final a2 = await reload(a.id);
      expect(a2.status, SessionStatus.active);
      expect(a2.startedAt, firstStart, reason: 'the first start is kept');
      expect(a2.accumulatedSeconds, 15 * 60);
      expect(elapsedSeconds(a2, h.now.millisecondsSinceEpoch), 20 * 60);
      final b2 = await reload(b.id);
      expect(b2.isParked, isTrue);
      expect(b2.accumulatedSeconds, 20 * 60);
    });

    test(
      'switching away from a paused session parks it with its seconds',
      () async {
        final a = await planned(taskA, hour: 10);
        final b = await planned(taskB, hour: 11);
        await start(a.id);
        h.advance(const Duration(minutes: 9));
        await service.pause(a.id);
        h.advance(const Duration(minutes: 40));
        await service.start(b.id, switchMode: SwitchMode.park);
        final parked = await reload(a.id);
        expect(parked.isParked, isTrue);
        expect(
          parked.accumulatedSeconds,
          9 * 60,
          reason: 'the pause is not study time',
        );
      },
    );

    test('"Finish and switch" completes the current session with its elapsed minutes', () async {
      final a = await planned(taskA, hour: 10);
      final b = await planned(taskB, hour: 11);
      await start(a.id);
      h.advance(const Duration(minutes: 33));
      final out = await service.start(
        b.id,
        switchMode: SwitchMode.finish,
      ) as SessionStarted;
      expect(out.session.status, SessionStatus.active);
      expect(out.finished!.session.id, a.id);
      final done = await reload(a.id);
      expect(done.status, SessionStatus.completed);
      expect(done.actualMinutes, 33);
      expect((await h.sessions.live())!.id, b.id);
    });

    test(
      'finish and switch honours minutes typed for the finished session',
      () async {
        final a = await planned(taskA, hour: 10);
        final b = await planned(taskB, hour: 11);
        await start(a.id);
        h.advance(const Duration(minutes: 33));
        await service.start(
          b.id,
          switchMode: SwitchMode.finish,
          finishedMinutes: 25,
        );
        expect((await reload(a.id)).actualMinutes, 25);
      },
    );

    test(
      'a failed switch rolls back: the current session stays running',
      () async {
        final a = await planned(taskA, hour: 10);
        final b = await planned(taskB, hour: 11);
        await service.skip(b.id); // b can no longer start
        await start(a.id);
        h.advance(const Duration(minutes: 10));
        final before = await fullDump(h.db);
        for (final mode in SwitchMode.values) {
          await expectLater(
            service.start(b.id, switchMode: mode),
            throwsA(isA<SessionTransitionFailure>()),
          );
        }
        expect(await fullDump(h.db), before);
        expect((await reload(a.id)).status, SessionStatus.active);
      },
    );

    test(
      'finish and switch on a long-running session asks for minutes first',
      () async {
        final a = await planned(taskA, hour: 10, minutes: 30);
        final b = await planned(taskB, hour: 14);
        await start(a.id);
        h.advance(const Duration(minutes: 30 + 61));
        final before = await fullDump(h.db);
        final out = await service.start(b.id, switchMode: SwitchMode.finish);
        expect(out, isA<MinutesNeeded>());
        expect((out as MinutesNeeded).sessionId, a.id);
        expect(out.guard.prefillMinutes, 30);
        expect(await fullDump(h.db), before);

        // The student confirms 30 minutes: now it goes through.
        final done = await service.start(
          b.id,
          switchMode: SwitchMode.finish,
          finishedMinutes: 30,
        ) as SessionStarted;
        expect(done.finished!.session.actualMinutes, 30);
      },
    );
  });

  group('long-running guard', () {
    Future<StudySession> startedAndAdvanced(int minutes) async {
      final s = await planned(taskA, minutes: 60);
      await start(s.id);
      h.advance(Duration(minutes: minutes));
      return s;
    }

    test('planned + 59 minutes completes without asking', () async {
      final s = await startedAndAdvanced(60 + 59);
      expect(await service.guardFor(s.id), isNull);
      final out = await service.complete(s.id) as SessionFinished;
      expect(out.session.actualMinutes, 119);
    });

    test(
      'planned + 60 minutes still completes (the guard is strict)',
      () async {
        final s = await startedAndAdvanced(60 + 60);
        expect(await service.complete(s.id), isA<SessionFinished>());
      },
    );

    test(
      'planned + 61 minutes asks, prefilled with the planned duration',
      () async {
        final s = await startedAndAdvanced(60 + 61);
        final guard = await service.guardFor(s.id);
        expect(guard, isNotNull);
        final out = await service.complete(s.id);
        expect(out, isA<MinutesNeeded>());
        expect((out as MinutesNeeded).guard.prefillMinutes, 60);
        expect(
          (await reload(s.id)).status,
          SessionStatus.active,
          reason: 'nothing was recorded',
        );
      },
    );

    test('answering the guard records the confirmed minutes', () async {
      final s = await startedAndAdvanced(60 + 61);
      final out =
          await service.complete(s.id, actualMinutes: 55) as SessionFinished;
      expect(out.session.actualMinutes, 55);
      expect(out.session.status, SessionStatus.completed);
    });

    test(
      'a pause drops the running segment, so the guard no longer applies',
      () async {
        final s = await startedAndAdvanced(60 + 61);
        await service.pause(s.id);
        expect(await service.guardFor(s.id), isNull);
        expect(await service.complete(s.id), isA<SessionFinished>());
      },
    );
  });

  group('timing', () {
    test('20 pause/resume cycles leave zero drift', () async {
      final s = await planned(taskA, minutes: 600);
      await start(s.id);
      var expected = 0;
      for (var i = 0; i < 20; i++) {
        h.advance(const Duration(minutes: 7, seconds: 13));
        expected += 7 * 60 + 13;
        final paused = await service.pause(s.id);
        expect(paused.accumulatedSeconds, expected, reason: 'cycle $i pause');
        h.advance(const Duration(minutes: 2, seconds: 41));
        await service.resume(s.id);
        expect(
          elapsedSeconds(await reload(s.id), h.now.millisecondsSinceEpoch),
          expected,
          reason: 'cycle $i resume adds nothing',
        );
      }
      h.advance(const Duration(minutes: 7, seconds: 13));
      expected += 7 * 60 + 13;
      final out = await service.complete(s.id) as SessionFinished;
      expect(out.session.accumulatedSeconds, expected);
      expect(expected, 21 * (7 * 60 + 13));
      expect(out.session.actualMinutes, defaultActualMinutes(expected));
    });

    test(
      'clock moved back 10 minutes: elapsed never negative, nothing breaks',
      () async {
        final s = await planned(taskA);
        await start(s.id);
        h.advance(const Duration(minutes: 5));
        h.advance(const Duration(minutes: -15)); // now 09:50, started at 10:00
        final running = await reload(s.id);
        expect(elapsedSeconds(running, h.now.millisecondsSinceEpoch), 0);

        final paused = await service.pause(s.id);
        expect(paused.accumulatedSeconds, 0);
        await service.resume(s.id);
        h.advance(const Duration(minutes: 8));
        final out = await service.complete(s.id) as SessionFinished;
        expect(out.session.actualMinutes, 8);
        expect(out.session.endedAt!.isBefore(out.session.startedAt!), isFalse);
      },
    );

    test(
      'completing with the clock behind startedAt keeps endedAt >= startedAt',
      () async {
        final s = await planned(taskA);
        await start(s.id);
        h.advance(const Duration(minutes: -10));
        final out = await service.complete(s.id) as SessionFinished;
        expect(out.session.endedAt, out.session.startedAt);
        expect(out.session.actualMinutes, 0);
      },
    );

    test('a session spanning midnight records real elapsed minutes', () async {
      final s = await h.addSession(taskA, '2026-10-14', 23, 30, minutes: 60);
      h.setLocalNow('2026-10-14', 23, 30);
      await start(s.id);
      h.setLocalNow('2026-10-15', 0, 20);
      final out = await service.complete(s.id) as SessionFinished;
      expect(out.session.actualMinutes, 50);
      final zone = h.zone;
      expect(
        zone
            .fromInstant(out.session.startedAt!.millisecondsSinceEpoch)
            .date
            .toIso(),
        '2026-10-14',
      );
      expect(
        zone
            .fromInstant(out.session.endedAt!.millisecondsSinceEpoch)
            .date
            .toIso(),
        '2026-10-15',
      );
    });

    // (label, date, wall-clock minute of day two real hours after 00:30)
    for (final (label, date, wallEnd) in [
      ('spring forward', '2026-03-08', 3 * 60 + 30),
      ('fall back', '2026-11-01', 1 * 60 + 30),
    ]) {
      test(
        'a session across a daylight-saving change ($label, New York) counts real minutes',
        () async {
          await boot(harness: PlanHarness(zone: newYork()));
          // 00:30 local to 02:30 local: spring forward loses an hour, fall back
          // repeats one.
          final s = await h.addSession(taskA, date, 0, 30, minutes: 120);
          h.setLocalNow(date, 0, 30);
          await start(s.id);
          h.advance(const Duration(minutes: 120));
          final out = await service.complete(s.id) as SessionFinished;
          expect(
            h.zone
                .fromInstant(out.session.endedAt!.millisecondsSinceEpoch)
                .minuteOfDay,
            wallEnd,
            reason:
                'the wall clock jumped, so wall time would give another answer',
          );
          expect(out.session.actualMinutes, 120);
          expect(out.session.plannedMinutes, 120);
        },
      );
    }
  });

  group('attention from sessions', () {
    test('a plain complete close to the plan raises nothing', () async {
      final s = await planned(taskA);
      await start(s.id);
      h.advance(const Duration(minutes: 55));
      final out = await service.complete(s.id) as SessionFinished;
      expect(out.significantDifference, isFalse);
      expect(attention.reasons, isEmpty);
    });

    test(
      'a complete far from the plan raises the effort difference once',
      () async {
        final s = await planned(taskA);
        await start(s.id);
        h.advance(const Duration(minutes: 20)); // 40 min short = 67 %
        final out = await service.complete(s.id) as SessionFinished;
        expect(out.significantDifference, isTrue);
        expect(attention.kinds, [AttentionKind.effortDifference]);
      },
    );

    test('the rule reads the Settings values, not constants', () async {
      final current = await h.settings.planningDefaults();
      await h.settings.savePlanningDefaults(
        current.copyWith(significantDiffPct: 90, significantDiffMinutes: 5),
      );
      final s = await planned(taskA);
      await start(s.id);
      h.advance(const Duration(minutes: 20)); // 67 % < 90 %
      final out = await service.complete(s.id) as SessionFinished;
      expect(out.significantDifference, isFalse);
      expect(attention.reasons, isEmpty);
    });

    test(
      '"Studied some" far from the plan also raises the effort difference',
      () async {
        final s = await planned(taskA);
        await start(s.id);
        h.advance(const Duration(minutes: 10));
        final out = await service.skip(s.id, studiedMinutes: 10);
        expect(out.significantDifference, isTrue);
        expect(attention.kinds, [
          AttentionKind.sessionSkipped,
          AttentionKind.effortDifference,
        ]);
      },
    );

    test('start, pause and resume raise nothing', () async {
      final s = await planned(taskA);
      await start(s.id);
      await service.pause(s.id);
      await service.resume(s.id);
      expect(attention.calls, isEmpty);
    });
  });

  group('pin and unpin', () {
    test('toggles a planned session and nothing else about it', () async {
      final s = await planned(taskA);
      final pinned = await service.setPinned(s.id, true);
      expect(pinned.isPinned, isTrue);
      expect(pinned.plannedStart, s.plannedStart);
      final unpinned = await service.setPinned(s.id, false);
      expect(unpinned.isPinned, isFalse);
      expect(attention.calls, isEmpty, reason: 'pinning is not a trigger');
    });

    test('a started or finished session cannot be pinned', () async {
      final s = await planned(taskA);
      await start(s.id);
      await expectLater(
        service.setPinned(s.id, true),
        throwsA(isA<SessionTransitionFailure>()),
      );
      await service.complete(s.id, actualMinutes: 1);
      await expectLater(
        service.setPinned(s.id, false),
        throwsA(isA<SessionTransitionFailure>()),
      );
      await expectLater(
        service.setPinned('nope', true),
        throwsA(isA<NotFoundFailure>()),
      );
    });
  });

  group('undo never restores a live session', () {
    test('a live row of a deleted task comes back skipped, the other session stays the only live one', () async {
      final a = await planned(taskA, hour: 10);
      final b = await planned(taskB, hour: 11);
      // Task A is deleted while its session is planned...
      final undo = await h.tasks.delete(taskA);
      // ...and (as an older build could leave it) the tombstoned row says
      // active with a running segment.
      await h.db.customUpdate(
        "UPDATE study_sessions SET status = 'active', started_at = ?, "
        'segment_started_at = ?, accumulated_seconds = 600 WHERE id = ?',
        variables: [
          Variable.withInt(h.now.millisecondsSinceEpoch),
          Variable.withInt(h.now.millisecondsSinceEpoch),
          Variable.withString(a.id),
        ],
      );
      // The student starts another session meanwhile.
      await start(b.id);
      await undo.undo();

      final restored = await reload(a.id);
      expect(restored.status, SessionStatus.skipped);
      expect(restored.isLive, isFalse);
      expect(restored.segmentStartedAt, isNull);
      expect(restored.actualMinutes, 10, reason: 'the studied time is kept');
      expect((await h.sessions.live())!.id, b.id);
      final live = await h.db
          .customSelect(
            'SELECT COUNT(*) AS n FROM study_sessions WHERE status IN '
            "('active','paused') AND deleted_at IS NULL",
          )
          .getSingle();
      expect(live.read<int>('n'), 1);
    });

    test('a live session blocks deleting its task (SEM-SESSION-002)', () async {
      final a = await planned(taskA);
      await start(a.id);
      await expectLater(
        h.tasks.delete(taskA),
        throwsA(isA<TaskHasLiveSessionFailure>()),
      );
    });
  });
}
