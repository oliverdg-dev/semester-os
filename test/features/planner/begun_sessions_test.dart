import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/planner/domain/proposal.dart';
import 'package:semester_os/features/sessions/application/session_placement.dart';
import 'package:semester_os/features/sessions/data/study_session_repository.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/plan_harness.dart';

/// A session the student has begun keeps its studied time through every plan
/// (ARCHITECTURE §7), whatever its pin says. Unpinned parked rows exist in
/// installed databases, so the rule cannot depend on the pin.

/// Tuesday 13 October 15:00 (Manila), study times 16:00-20:00, one 120 min
/// "Essay" due Friday.
Future<({PlanHarness h, String essay})> _student([PlanHarness? harness]) async {
  // 07:00Z is 15:00 in Manila.
  final h = harness ?? PlanHarness(now: '2026-10-13 07:00');
  await h.addDailyWindow(16 * 60, 20 * 60);
  final essay = await h.addTask('Essay', estimate: 120, date: '2026-10-16');
  return (h: h, essay: essay.id);
}

/// A parked session: 60 min at [hour]:[minute] today, 600 s studied.
Future<StudySession> _parked(
  PlanHarness h,
  String task, {
  int hour = 17,
  int minute = 0,
  bool pinned = false,
  int seconds = 600,
}) => h.addSession(
  task,
  '2026-10-13',
  hour,
  minute,
  pinned: pinned,
  startedAt: h.now.subtract(const Duration(hours: 1)),
  accumulatedSeconds: seconds,
);

/// Studied seconds over every live session.
Future<int> _studied(PlanHarness h) async => (await h.sessions.listAll())
    .fold<int>(0, (sum, s) => sum + s.accumulatedSeconds);

/// Planned minutes the proposal puts down for one task.
int _proposed(Proposal p, String task) => p.sessions
    .where((s) => s.taskKey == task)
    .fold(0, (sum, s) => sum + (s.endUtcMs - s.startUtcMs) ~/ 60000);

/// Fails when a proposed session overlaps [s].
void _expectClear(Proposal p, StudySession s) {
  for (final n in p.sessions) {
    expect(
      n.startUtcMs < s.plannedEnd.millisecondsSinceEpoch &&
          n.endUtcMs > s.plannedStart.millisecondsSinceEpoch,
      isFalse,
      reason: 'proposed over the begun session',
    );
  }
}

class _FailingSessions extends StudySessionRepository {
  _FailingSessions(super.db, {required super.clock});

  bool fail = false;

  @override
  Future<StudySession> insertInTransaction(NewStudySession input) {
    if (fail) throw StateError('disk on fire');
    return super.insertInTransaction(input);
  }
}

void main() {
  group('Accept keeps every begun session and its studied time', () {
    for (final (name, pinned, seconds) in [
      ('parked, pinned', true, 600),
      ('parked, unpinned (a row from an earlier build)', false, 600),
      ('started but 0 seconds studied, unpinned', false, 0),
    ]) {
      test(name, () async {
        final (:h, :essay) = await _student();
        final s = await _parked(h, essay, pinned: pinned, seconds: seconds);
        final proposal = await h.service.generate();
        await h.service.accept(proposal);
        final kept = await h.sessions.find(s.id);
        expect(kept, isNotNull, reason: 'Accept deleted a begun session');
        expect(kept!.accumulatedSeconds, seconds);
        expect(await _studied(h), seconds);
        _expectClear(proposal, s);
        // 120 estimated, 60 committed to the parked session (the studied part
        // is inside its 60): exactly 60 left to place.
        expect(_proposed(proposal, essay), 60);
        final slots = [
          ...proposal.diff.removed.map((r) => r.before.sessionId),
          ...proposal.diff.moved.map((m) => m.before.sessionId),
        ];
        expect(slots, isNot(contains(s.id)));
      });
    }

    test('several begun sessions: two parked and one active', () async {
      final (:h, :essay) = await _student();
      await _parked(h, essay, hour: 17);
      await _parked(h, essay, hour: 18, minute: 15, seconds: 900);
      await h.addSession(
        essay,
        '2026-10-13',
        19,
        30,
        minutes: 25,
        status: SessionStatus.active,
        startedAt: h.now,
        segmentStartedAt: h.now,
        accumulatedSeconds: 120,
      );
      final before = await _studied(h);
      await h.service.accept(await h.service.generate());
      expect(await _studied(h), before);
      expect(
        (await h.sessions.listAll()).where((s) => s.startedAt != null),
        hasLength(3),
      );
    });

    test('paused', () async {
      final (:h, :essay) = await _student();
      final s = await h.addSession(
        essay,
        '2026-10-13',
        17,
        0,
        status: SessionStatus.paused,
        startedAt: h.now,
        accumulatedSeconds: 600,
      );
      await h.service.accept(await h.service.generate());
      expect((await h.sessions.find(s.id))!.status, SessionStatus.paused);
      expect(await _studied(h), 600);
    });

    for (final (name, hour, minute) in [
      ('start in the past', 14, 30),
      ('start exactly now', 15, 0),
      ('start ahead', 17, 0),
    ]) {
      test('unpinned parked, $name', () async {
        final (:h, :essay) = await _student();
        final s = await _parked(h, essay, hour: hour, minute: minute);
        final proposal = await h.service.generate();
        _expectClear(proposal, s);
        expect(_proposed(proposal, essay), 60);
        await h.service.accept(proposal);
        expect(await h.sessions.find(s.id), isNotNull);
        expect(await _studied(h), 600);
      });
    }

    test('an ad-hoc session and an untouched unpinned one: only the latter '
        'is replaced', () async {
      final (:h, :essay) = await _student();
      final adHoc = await h.addSession(
        essay,
        '2026-10-13',
        17,
        0,
        minutes: 25,
        adHoc: true,
      );
      final plain = await h.addSession(essay, '2026-10-13', 18, 0);
      await h.service.accept(await h.service.generate());
      final ids = [for (final s in await h.sessions.listAll()) s.id];
      expect(ids, contains(adHoc.id));
      expect(ids, isNot(contains(plain.id)), reason: '${plain.id} $ids');
    });

    test('a proposal made before the session was begun is stale', () async {
      final (:h, :essay) = await _student();
      final s = await h.addSession(essay, '2026-10-13', 17, 0);
      final proposal = await h.service.generate();
      await h.sessions.start(s.id);
      await h.sessions.pause(s.id);
      final dump = await fullDump(h.db);
      await expectLater(
        h.service.accept(proposal),
        throwsA(isA<PlanChangedFailure>()),
      );
      expect(await fullDump(h.db), dump);
    });

    test('a failed Accept rolls back and writes nothing', () async {
      late _FailingSessions repo;
      final (:h, :essay) = await _student(
        PlanHarness(
          now: '2026-10-13 07:00',
          sessionRepository: (db, clock, ids) =>
              repo = _FailingSessions(db, clock: clock),
        ),
      );
      await h.addSession(essay, '2026-10-13', 16, 0, minutes: 25);
      await _parked(h, essay);
      final proposal = await h.service.generate();
      repo.fail = true;
      final dump = await fullDump(h.db);
      await expectLater(h.service.accept(proposal), throwsA(anything));
      expect(await fullDump(h.db), dump);
    });

    test(
      'after a restart the unpinned parked row is still protected',
      () async {
        final dir = await Directory.systemTemp.createTemp('begun');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/db.sqlite');

        final first = PlanHarness(
          now: '2026-10-13 07:00',
          database: AppDatabase.file(file),
        );
        final (h: _, :essay) = await _student(first);
        final s = await _parked(first, essay);
        await first.db.close();

        final again = PlanHarness(
          now: '2026-10-13 07:00',
          database: AppDatabase.file(file),
        );
        await again.service.accept(await again.service.generate());
        expect((await again.sessions.find(s.id))!.accumulatedSeconds, 600);
        expect(await _studied(again), 600);
      },
    );
  });

  group('a parked session that has ended leaves its remainder to the plan', () {
    Future<(PlanHarness, String)> repro() async {
      final h = PlanHarness(now: '2026-10-13 07:00');
      await h.addDailyWindow(16 * 60, 20 * 60);
      final task = await h.addTask('Essay', estimate: 180, date: '2026-10-14');
      return (h, task.id);
    }

    Future<void> park(PlanHarness h, String task, String date, int hour) =>
        h.addSession(
          task,
          date,
          hour,
          0,
          pinned: true,
          startedAt: h.instant(date, hour),
          accumulatedSeconds: 60,
        );

    test('three ended on Monday: 177 minutes are proposed', () async {
      final (h, essay) = await repro();
      for (final hour in [9, 10, 11]) {
        await park(h, essay, '2026-10-12', hour);
      }
      final proposal = await h.service.generate();
      expect(_proposed(proposal, essay), 177);
      await h.service.accept(proposal);
      expect(await _studied(h), 180);
    });

    test('two ended and one still ahead: the one ahead counts once', () async {
      final (h, essay) = await repro();
      await park(h, essay, '2026-10-12', 9);
      await park(h, essay, '2026-10-12', 10);
      await park(h, essay, '2026-10-13', 16);
      // 180 - 3 studied - 59 still to come.
      expect(_proposed(await h.service.generate(), essay), 118);
    });

    test('in progress: it covers its unstudied minutes', () async {
      final (h, essay) = await repro();
      h.setLocalNow('2026-10-13', 16, 30);
      await park(h, essay, '2026-10-13', 16);
      expect(_proposed(await h.service.generate(), essay), 120);
    });
  });

  group('the other paths that could move or drop studied time', () {
    for (final (name, pinned, seconds) in [
      ('parked, pinned', true, 600),
      ('parked, unpinned', false, 600),
      ('started with 0 seconds', false, 0),
    ]) {
      test('$name: unpin, edit time and remove are refused, nothing is '
          'written', () async {
        final (:h, :essay) = await _student();
        final s = await _parked(h, essay, pinned: pinned, seconds: seconds);
        final dump = await fullDump(h.db);
        final refused = throwsA(
          isA<SessionTransitionFailure>().having(
            (f) => f.code,
            'code',
            'SEM-SESSION-005',
          ),
        );
        await expectLater(h.sessions.setPinned(s.id, false), refused);
        await expectLater(
          h.sessions.updateTime(
            s.id,
            start: h.instant('2026-10-14', 16),
            end: h.instant('2026-10-14', 17),
          ),
          refused,
        );
        await expectLater(h.sessions.remove(s.id), refused);
        expect(await fullDump(h.db), dump);
      });
    }

    test('a session never begun can still be pinned and unpinned', () async {
      final (:h, :essay) = await _student();
      final s = await h.addSession(essay, '2026-10-13', 17, 0, pinned: true);
      expect((await h.sessions.setPinned(s.id, false)).isPinned, isFalse);
    });

    test('pinning a legacy unpinned parked session is allowed', () async {
      final (:h, :essay) = await _student();
      final s = await _parked(h, essay);
      expect((await h.sessions.setPinned(s.id, true)).isPinned, isTrue);
    });

    test('the SQL filter and the rule agree', () async {
      final (:h, :essay) = await _student();
      await _parked(h, essay);
      await _parked(h, essay, hour: 18, minute: 15, seconds: 0);
      // Studied time without a start instant still counts as begun.
      await h.addSession(essay, '2026-10-14', 16, 0, accumulatedSeconds: 1);
      await h.addSession(essay, '2026-10-14', 17, 0, pinned: true);
      await h.addSession(essay, '2026-10-14', 18, 0, adHoc: true);
      final plain = await h.addSession(essay, '2026-10-14', 19, 0);
      final sql = await h.sessions.plannedFrom(
        h.now.millisecondsSinceEpoch,
        windowStartUtcMs: h.ms('2026-10-13', 0),
        windowEndUtcMs: h.ms('2026-10-20', 0),
        replaceableOnly: true,
      );
      expect([for (final s in sql) s.id], [plain.id]);
      expect(
        [
          for (final s in await h.sessions.listAll())
            if (s.planMayReplace) s.id,
        ],
        [plain.id],
      );
    });

    test('Study now leaves an unpinned parked session alone, even one with '
        'only studied seconds', () async {
      final (:h, :essay) = await _student();
      final a = await _parked(h, essay, hour: 15, minute: 10);
      final b = await h.addSession(
        essay,
        '2026-10-13',
        16,
        15,
        accumulatedSeconds: 60,
      );
      await h.sessions.studyNow(
        taskId: essay,
        start: h.now,
        end: h.now.add(const Duration(hours: 3)),
      );
      for (final s in [a, b]) {
        final kept = (await h.sessions.find(s.id))!;
        expect(kept.plannedStart, s.plannedStart);
        expect(kept.plannedEnd, s.plannedEnd);
        expect(kept.accumulatedSeconds, s.accumulatedSeconds);
      }
    });

    test('an unpinned parked session counts toward the daily limit of a '
        'placement, because the plan will keep it', () async {
      final (:h, :essay) = await _student();
      await _parked(h, essay);
      final other = await h.addSession(essay, '2026-10-13', 18, 30);
      final check = checkPlacement(
        session: other,
        startUtcMs: h.ms('2026-10-13', 18, 30),
        endUtcMs: h.ms('2026-10-13', 19, 30),
        others: await h.sessions.listAll(),
        windows: await h.availability.windows(),
        busyTimes: await h.availability.busyTimes(),
        dailyLimitMinutes: 90,
        zone: h.zone,
      );
      expect(check.worstDayMinutes, 120);
      expect(check.overDailyLimit, isTrue);
    });
  });
}
