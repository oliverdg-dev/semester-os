import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/domain/scheduling_settings.dart';
import 'package:semester_os/features/sessions/application/session_service.dart';
import 'package:semester_os/features/sessions/data/study_session_repository.dart';
import 'package:semester_os/features/sessions/domain/session_state_machine.dart';
import 'package:semester_os/features/sessions/domain/study_now.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/plan_harness.dart';
import '../../support/session_support.dart';

const _day = '2026-10-14';

StudySession _planned(
  String id,
  int startMin,
  int endMin, {
  SessionStatus status = SessionStatus.planned,
  DateTime? startedAt,
  int accumulated = 0,
}) {
  final base = DateTime.utc(2026, 10, 14, 8);
  return StudySession(
    id: id,
    taskId: 't',
    plannedStart: base.add(Duration(minutes: startMin)),
    plannedEnd: base.add(Duration(minutes: endMin)),
    status: status,
    isPinned: false,
    isAdHoc: false,
    startedAt: startedAt,
    endedAt: null,
    segmentStartedAt: status == SessionStatus.active ? base : null,
    accumulatedSeconds: accumulated,
    actualMinutes: null,
    createdAt: base,
    updatedAt: base,
  );
}

DateTime _m(int minutes) =>
    DateTime.utc(2026, 10, 14, 8).add(Duration(minutes: minutes));

void main() {
  group('planOverlapActions (pure)', () {
    List<OverlapAction> run(
      List<StudySession> s, {
      int from = 60,
      int to = 120,
    }) => planOverlapActions(start: _m(from), end: _m(to), sessions: s);

    test('a session ending after the new one starts keeps its head', () {
      final actions = run([_planned('a', 0, 90)]); // 0-90 vs 60-120
      expect(actions.single, isA<ShortenEnd>());
      expect((actions.single as ShortenEnd).newEnd, _m(60));
    });

    test('a session starting inside the new one keeps its tail', () {
      final actions = run([_planned('a', 90, 200)]); // 90-200 vs 60-120
      expect(actions.single, isA<ShortenStart>());
      expect((actions.single as ShortenStart).newStart, _m(120));
    });

    test('a session around the new one keeps both sides', () {
      final actions = run([_planned('a', 0, 200)]);
      final split = actions.single as SplitAround;
      expect(split.headEnd, _m(60));
      expect(split.tailStart, _m(120));
      expect(split.tailEnd, _m(200));
    });

    test('a session wholly inside is superseded', () {
      expect(run([_planned('a', 70, 110)]).single, isA<Supersede>());
      expect(run([_planned('a', 60, 120)]).single, isA<Supersede>());
    });

    test('touching is not overlapping', () {
      expect(run([_planned('a', 0, 60), _planned('b', 120, 180)]), isEmpty);
    });

    test('a piece of 4 minutes is dropped, one of 5 is kept', () {
      // Head 4 min (56-60), nothing after: superseded.
      expect(run([_planned('a', 56, 100)]).single, isA<Supersede>());
      // Head 5 min (55-60): kept.
      final kept = run([_planned('a', 55, 100)]).single;
      expect(kept, isA<ShortenEnd>());
      // Tail 4 and 5 minutes.
      expect(run([_planned('a', 80, 124)]).single, isA<Supersede>());
      expect(run([_planned('a', 80, 125)]).single, isA<ShortenStart>());
      // Head fine, tail too short: only the head survives.
      expect(run([_planned('a', 0, 124)]).single, isA<ShortenEnd>());
    });

    test('only planned sessions are touched; parked ones are left alone', () {
      final others = [
        _planned('active', 0, 200, status: SessionStatus.active),
        _planned('paused', 0, 200, status: SessionStatus.paused),
        _planned('done', 0, 200, status: SessionStatus.completed),
        _planned('skipped', 0, 200, status: SessionStatus.skipped),
        _planned('parked', 0, 200, startedAt: _m(0), accumulated: 600),
      ];
      expect(run(others), isEmpty);
    });

    test('several overlapped sessions come out in start order', () {
      final actions = run([
        _planned('c', 100, 160),
        _planned('a', 0, 70),
        _planned('b', 75, 90),
      ]);
      expect(actions.map((a) => a.sessionId), ['a', 'b', 'c']);
      expect(actions.map((a) => a.runtimeType), [
        ShortenEnd,
        Supersede,
        ShortenStart,
      ]);
    });
  });

  group('Study now', () {
    late PlanHarness h;
    late RecordingAttention attention;
    late SessionService service;
    late String task;
    late String other;

    setUp(() async {
      h = PlanHarness();
      attention = RecordingAttention();
      service = sessionServiceFor(h, attention);
      task = (await h.addTask('Essay', estimate: 600)).id;
      other = (await h.addTask('Reading', estimate: 600)).id;
      h.setLocalNow(_day, 10);
    });

    Future<SessionStarted> studyNow({int? minutes, String? taskId}) async =>
        await service.studyNow(taskId ?? task, minutes: minutes)
            as SessionStarted;

    Future<StudySession> reload(String id) async =>
        (await h.sessions.find(id))!;

    DateTime at(int hour, [int minute = 0]) => h.instant(_day, hour, minute);

    test(
      'starts a running ad-hoc, pinned session of the preferred length',
      () async {
        final out = await studyNow();
        final s = out.session;
        expect(s.status, SessionStatus.active);
        expect(s.isAdHoc, isTrue);
        expect(s.isPinned, isTrue);
        expect(s.plannedStart, h.now);
        expect(s.plannedMinutes, 50, reason: 'the default preferred length');
        expect(s.startedAt, h.now);
        expect(s.segmentStartedAt, h.now);
        expect((await h.sessions.live())!.id, s.id);
        expect((await h.tasks.find(task))!.status, TaskStatus.inProgress);
        expect(out.overlapActions, isEmpty);
        expect(attention.reasons, isEmpty, reason: 'nothing was overlapped');
      },
    );

    test('the length follows Settings and can be given', () async {
      await h.scheduling.save(
        SchedulingSettings.standard.copyWith(preferredSessionMinutes: 25),
      );
      final a = await studyNow();
      expect(a.session.plannedMinutes, 25);
      await service.complete(a.session.id, actualMinutes: 25);
      final b = await studyNow(minutes: 90);
      expect(b.session.plannedMinutes, 90);
    });

    test(
      'exempt from the availability conflict: works with no study times',
      () async {
        expect(await h.availability.windows(), isEmpty);
        final out = await studyNow();
        expect(out.session.status, SessionStatus.active);
      },
    );

    test('exempt even outside the study times and on a busy time', () async {
      await h.addDailyWindow(18 * 60, 21 * 60);
      final out = await studyNow(); // 10:00, outside
      expect(out.session.isAdHoc, isTrue);
    });

    test(
      'shortens a planned session it starts in the middle of (overlap test)',
      () async {
        final planned = await h.addSession(
          task,
          _day,
          9,
          30,
          minutes: 60,
        ); // 9:30-10:30
        final out = await studyNow(); // 10:00-10:50
        final kept = await reload(planned.id);
        expect(out.overlapActions.single, isA<ShortenEnd>());
        expect(kept.plannedStart, at(9, 30));
        expect(kept.plannedEnd, at(10), reason: 'ends where Study now begins');
        expect(kept.status, SessionStatus.planned);
        await expectNoOverlap(h);
      },
    );

    test(
      'shortens a planned session that starts during it (keeps the tail)',
      () async {
        final planned = await h.addSession(
          task,
          _day,
          10,
          30,
          minutes: 90,
        ); // 10:30-12:00
        await studyNow(); // 10:00-10:50
        final kept = await reload(planned.id);
        expect(kept.plannedStart, at(10, 50));
        expect(kept.plannedEnd, at(12));
        await expectNoOverlap(h);
      },
    );

    test('splits a planned session it lands inside of', () async {
      final planned = await h.addSession(
        task,
        _day,
        9,
        0,
        minutes: 240,
      ); // 9:00-13:00
      final out = await studyNow(minutes: 30); // 10:00-10:30
      expect(out.overlapActions.single, isA<SplitAround>());
      final live = await h.sessions.listAll();
      final head = live.firstWhere((s) => s.id == planned.id);
      expect(head.plannedStart, at(9));
      expect(head.plannedEnd, at(10));
      final tail = live.firstWhere(
        (s) => s.status == SessionStatus.planned && s.id != planned.id,
      );
      expect(tail.plannedStart, at(10, 30));
      expect(tail.plannedEnd, at(13));
      expect(tail.taskId, task);
      await expectNoOverlap(h);
    });

    test('supersedes a planned session wholly inside it', () async {
      final inside = await h.addSession(other, _day, 10, 10, minutes: 30);
      final out = await studyNow(); // 10:00-10:50
      expect(out.overlapActions.single, isA<Supersede>());
      expect(await h.sessions.find(inside.id), isNull, reason: 'soft-deleted');
      final raw = await h.db
          .customSelect(
            'SELECT deleted_at FROM study_sessions WHERE id = ?',
            variables: [Variable.withString(inside.id)],
          )
          .getSingle();
      expect(
        raw.read<int?>('deleted_at'),
        isNotNull,
        reason: 'a tombstone, not a purge',
      );
      await expectNoOverlap(h);
    });

    test('a pinned planned session is shortened as well', () async {
      final pinned = await h.addSession(
        task,
        _day,
        9,
        30,
        minutes: 60,
        pinned: true,
      );
      await studyNow();
      expect((await reload(pinned.id)).plannedEnd, at(10));
    });

    test('completed, skipped and parked sessions are left alone', () async {
      final done = await h.addSession(
        task,
        _day,
        9,
        0,
        minutes: 120,
        status: SessionStatus.completed,
        startedAt: at(9),
        endedAt: at(10, 30),
        actualMinutes: 90,
      );
      final out = await studyNow();
      expect(out.overlapActions, isEmpty);
      expect((await reload(done.id)).plannedEnd, at(11));
    });

    test('raises "Your plan needs attention" once, only when a plan was overlapped', () async {
      await h.addSession(task, _day, 9, 30, minutes: 90);
      final out = await studyNow();
      expect(attention.kinds, [AttentionKind.studyNow]);
      expect(attention.reasons.single.subjectId, out.session.id);
      // Nothing is planned any more: the next Study now raises nothing new.
      await service.complete(out.session.id, actualMinutes: 50);
      final before = attention.calls.length;
      await studyNow();
      expect(attention.calls.length, before);
    });

    test(
      'with another session running it asks to switch and changes nothing',
      () async {
        final a = await h.addSession(task, _day, 10, 0, minutes: 60);
        await h.addSession(other, _day, 10, 30, minutes: 60);
        await service.start(a.id);
        final before = await fullDump(h.db);
        final out = await service.studyNow(other);
        expect(out, isA<SwitchNeeded>());
        expect((out as SwitchNeeded).current.id, a.id);
        expect(await fullDump(h.db), before);
        expect(attention.reasons, isEmpty);
      },
    );

    test(
      'switching: park or finish the running session, then study now',
      () async {
        final a = await h.addSession(task, _day, 10, 0, minutes: 60);
        await service.start(a.id);
        h.advance(const Duration(minutes: 20));
        final out = await service.studyNow(
          other,
          switchMode: SwitchMode.park,
        ) as SessionStarted;
        expect(out.session.taskId, other);
        expect((await reload(a.id)).isParked, isTrue);
        expect((await h.sessions.live())!.id, out.session.id);

        await service.complete(out.session.id, actualMinutes: 5);
        await service.start(a.id);
        h.advance(const Duration(minutes: 5));
        final fin = await service.studyNow(
          other,
          switchMode: SwitchMode.finish,
        ) as SessionStarted;
        expect(fin.finished!.session.id, a.id);
        expect((await reload(a.id)).status, SessionStatus.completed);
      },
    );

    test('a deleted or unknown task is NotFound and nothing changes', () async {
      final before = await fullDump(h.db);
      await expectLater(
        service.studyNow('nope'),
        throwsA(isA<NotFoundFailure>()),
      );
      await h.tasks.delete(other);
      await expectLater(
        service.studyNow(other),
        throwsA(isA<NotFoundFailure>()),
      );
      expect(
        (await fullDump(h.db))['study_sessions'],
        before['study_sessions'],
      );
    });

    test(
      'a failure while inserting the new session rolls the shortening back',
      () async {
        final failing = PlanHarness(
          sessionRepository: (db, clock, ids) =>
              _FailsOnAdHoc(db, clock: clock, ids: ids),
        );
        final t = (await failing.addTask('Essay', estimate: 600)).id;
        failing.setLocalNow(_day, 10);
        final planned = await failing.addSession(t, _day, 9, 30, minutes: 90);
        final inside = await failing.addSession(t, _day, 10, 10, minutes: 20);
        final before = await fullDump(failing.db);

        final svc = sessionServiceFor(failing, RecordingAttention());
        await expectLater(
          svc.studyNow(t),
          throwsA(isA<DatabaseWriteFailure>()),
        );
        expect(
          await fullDump(failing.db),
          before,
          reason: 'shortened and superseded sessions are back as they were',
        );
        expect(
          (await failing.sessions.find(planned.id))!.plannedEnd,
          failing.instant(_day, 11),
        );
        expect(await failing.sessions.find(inside.id), isNotNull);
        expect(await failing.sessions.live(), isNull);
      },
    );

    test(
      'a Study now session counts: the engine sees it as busy time',
      () async {
        // The ad-hoc session is pinned and ad-hoc, so the next plan keeps it
        // (accept_test covers the transaction; this checks the flags).
        final out = await studyNow();
        final s = await reload(out.session.id);
        expect([s.isAdHoc, s.isPinned], [true, true]);
      },
    );
  });
}

/// Fails when the ad-hoc session itself is inserted, after the planned
/// sessions it overlaps were already changed in the same transaction.
class _FailsOnAdHoc extends StudySessionRepository {
  _FailsOnAdHoc(super.db, {required super.clock, super.ids});

  @override
  Future<StudySession> insertInTransaction(NewStudySession input) {
    if (input.isAdHoc) throw const DatabaseWriteFailure();
    return super.insertInTransaction(input);
  }
}
