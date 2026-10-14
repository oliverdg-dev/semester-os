import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/planner/domain/proposal.dart';
import 'package:semester_os/features/planner/domain/scheduling_settings.dart';
import 'package:semester_os/features/sessions/data/study_session_repository.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;
import 'package:semester_scheduler/semester_scheduler.dart'
    show SchedulerConfig;

import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';
import '../../support/repo_harness.dart' show deletedAtOf;

/// A student with study times 16:00-20:00 every day and one task, "Essay"
/// (120 min, due Friday 16 October), on Tuesday 13 October at 15:00 local
/// (Asia/Manila unless a test says otherwise).
Future<({PlanHarness h, String essay})> _student({
  PlanHarness? harness,
  int estimate = 120,
}) async {
  final h = harness ?? PlanHarness();
  await h.addDailyWindow(16 * 60, 20 * 60);
  final essay = await h.addTask(
    'Essay',
    estimate: estimate,
    date: '2026-10-16',
  );
  return (h: h, essay: essay.id);
}

Matcher _refusedAs<T extends Failure>(String code) =>
    isA<T>().having((f) => f.code, 'code', code);

Future<List<String>> _liveIds(PlanHarness h) async => [
  for (final s in await h.sessions.listAll()) s.id,
];

/// A repository whose [failOnInsert]th insert (1-based) throws.
class _FailingSessions extends StudySessionRepository {
  _FailingSessions(super.db, {required super.clock, required this.failOnInsert})
    : super();

  final int failOnInsert;
  int inserts = 0;

  @override
  Future<StudySession> insertInTransaction(NewStudySession input) async {
    if (++inserts == failOnInsert) throw StateError('disk on fire');
    return super.insertInTransaction(input);
  }
}

/// A repository that stops inside the Accept transaction at the first insert
/// until the test lets it go.
class _GatedSessions extends StudySessionRepository {
  _GatedSessions(super.db, {required super.clock});

  final reached = Completer<void>();
  final release = Completer<void>();

  @override
  Future<StudySession> insertInTransaction(NewStudySession input) async {
    if (!reached.isCompleted) {
      reached.complete();
      await release.future;
    }
    return super.insertInTransaction(input);
  }
}

void main() {
  group('Verify: generate 15:00 with an existing 15:10 session', () {
    test(
      'accept at 15:12 is refused (SEM-PLAN-002) and nothing changes',
      () async {
        final (:h, :essay) = await _student();
        final existing = await h.addSession(
          essay,
          '2026-10-13',
          15,
          10,
          minutes: 50,
        );
        final proposal = await h.service.generate();
        expect(proposal.diff.replacedSessionIds, [existing.id]);
        final before = await fullDump(h.db);

        h.setLocalNow('2026-10-13', 15, 12);
        await expectLater(
          h.service.accept(proposal),
          throwsA(_refusedAs<PlanTimePassedFailure>('SEM-PLAN-002')),
        );

        expect(await fullDump(h.db), before, reason: 'refusal writes nothing');
        expect(await _liveIds(h), [existing.id]);
        await expectNoOverlap(h);
        expect(h.service.committing.value, isFalse);
      },
    );

    test(
      'accept at 15:01 succeeds: the old session is replaced, no overlap',
      () async {
        final (:h, :essay) = await _student();
        final existing = await h.addSession(
          essay,
          '2026-10-13',
          15,
          10,
          minutes: 50,
        );
        final proposal = await h.service.generate();

        h.setLocalNow('2026-10-13', 15, 1);
        final outcome = await h.service.accept(proposal);

        expect(outcome, isA<AcceptCommitted>());
        final live = await h.sessions.listAll();
        expect(live.map((s) => s.id), isNot(contains(existing.id)));
        expect(live, hasLength(proposal.sessions.length));
        expect(live.every((s) => s.status == SessionStatus.planned), isTrue);
        expect(
          [for (final s in live) s.plannedStart.millisecondsSinceEpoch],
          [for (final p in proposal.sessions) p.startUtcMs],
        );
        await expectNoOverlap(h);
        // The replaced session is only soft-deleted.
        expect(
          await deletedAtOf(h.db, 'study_sessions', existing.id),
          h.now.millisecondsSinceEpoch,
        );
      },
    );

    test('a pinned session at 15:10 also refuses an accept at 15:12', () async {
      final (:h, :essay) = await _student();
      await h.addSession(
        essay,
        '2026-10-13',
        15,
        10,
        minutes: 50,
        pinned: true,
      );
      final proposal = await h.service.generate();
      h.setLocalNow('2026-10-13', 15, 12);
      await expectLater(
        h.service.accept(proposal),
        throwsA(isA<PlanTimePassedFailure>()),
      );
      expect(await h.sessions.listAll(), hasLength(1));
    });

    test('the boundary: at the start instant is fine, one millisecond later is not', () async {
      for (final (offsetMs, refused) in [(0, false), (1, true)]) {
        final (:h, :essay) = await _student();
        await h.addSession(essay, '2026-10-13', 15, 10, minutes: 50);
        final proposal = await h.service.generate();
        h.setLocalNow('2026-10-13', 15, 10);
        h.advance(Duration(milliseconds: offsetMs));
        if (refused) {
          await expectLater(
            h.service.accept(proposal),
            throwsA(isA<PlanTimePassedFailure>()),
          );
        } else {
          expect(await h.service.accept(proposal), isA<AcceptCommitted>());
        }
      }
    });

    group('grace for the first proposed start (startRoundingMinutes)', () {
      /// Study time open at 15:00, generated at 15:00: the first proposed
      /// session starts at 15:00 itself. Accepts at 15:[minute] plus [extraMs].
      Future<void> openNow(
        int minute,
        int extraMs, {
        required bool refused,
        SchedulerConfig config = const SchedulerConfig(),
      }) async {
        final h = PlanHarness(config: config);
        await h.addDailyWindow(15 * 60, 20 * 60);
        await h.addTask('Essay', estimate: 60, date: '2026-10-16');
        final proposal = await h.service.generate();
        expect(proposal.earliestProposedStartUtcMs, h.ms('2026-10-13', 15));
        h.setLocalNow('2026-10-13', 15, minute);
        h.advance(Duration(milliseconds: extraMs));
        if (refused) {
          await expectLater(
            h.service.accept(proposal),
            throwsA(_refusedAs<PlanTimePassedFailure>('SEM-PLAN-002')),
          );
          expect(await h.sessions.listAll(), isEmpty);
        } else {
          expect(await h.service.accept(proposal), isA<AcceptCommitted>());
          expect(await h.sessions.listAll(), isNotEmpty);
        }
      }

      test('accept at 15:01 succeeds', () => openNow(1, 0, refused: false));

      test(
        'accept at 15:05:00.000 succeeds (the boundary)',
        () => openNow(5, 0, refused: false),
      );

      test(
        'accept at 15:05:00.001 is refused (SEM-PLAN-002)',
        () => openNow(5, 1, refused: true),
      );

      test(
        'the grace is the config value: 10 minutes moves the boundary',
        () async {
          const ten = SchedulerConfig(startRoundingMinutes: 10);
          await openNow(10, 0, refused: false, config: ten);
          await openNow(10, 1, refused: true, config: ten);
        },
      );

      test(
        'the grace is the config value: 1 minute moves it the other way',
        () async {
          const one = SchedulerConfig(startRoundingMinutes: 1);
          await openNow(1, 0, refused: false, config: one);
          await openNow(1, 1, refused: true, config: one);
          await openNow(5, 0, refused: true, config: one);
        },
      );

      test('the proposal carries the grace it was generated with', () async {
        final h = PlanHarness();
        await h.addDailyWindow(15 * 60, 20 * 60);
        expect(
          (await h.service.generate()).startGraceMs,
          5 * Duration.millisecondsPerMinute,
        );
      });

      test(
        'an existing planned session stays strict: no grace for it',
        () async {
          // A pinned session 15:02-15:12 inside open study time. At 15:03 its
          // start has passed, so Accept refuses, although the first proposed
          // start (after the pinned session and its break) is far away.
          final h = PlanHarness();
          await h.addDailyWindow(15 * 60, 20 * 60);
          final essay = (await h.addTask(
            'Essay',
            estimate: 60,
            date: '2026-10-16',
          )).id;
          await h.addSession(
            essay,
            '2026-10-13',
            15,
            2,
            minutes: 10,
            pinned: true,
          );
          final proposal = await h.service.generate();
          expect(
            proposal.earliestProposedStartUtcMs,
            greaterThan(h.ms('2026-10-13', 15, 8)),
          );
          h.setLocalNow('2026-10-13', 15, 3);
          await expectLater(
            h.service.accept(proposal),
            throwsA(_refusedAs<PlanTimePassedFailure>('SEM-PLAN-002')),
          );
        },
      );

      test('existing 15:10 session, study time open at 15:00: 15:12 refused, 15:01 succeeds', () async {
        for (final (minute, refused) in [(12, true), (1, false)]) {
          final h = PlanHarness();
          await h.addDailyWindow(15 * 60, 20 * 60);
          final essay = (await h.addTask(
            'Essay',
            estimate: 60,
            date: '2026-10-16',
          )).id;
          await h.addSession(essay, '2026-10-13', 15, 10, minutes: 50);
          final proposal = await h.service.generate();
          h.setLocalNow('2026-10-13', 15, minute);
          if (refused) {
            await expectLater(
              h.service.accept(proposal),
              throwsA(isA<PlanTimePassedFailure>()),
            );
          } else {
            expect(await h.service.accept(proposal), isA<AcceptCommitted>());
            await expectNoOverlap(h);
          }
        }
      });
    });

    test(
      'a planned session beyond the horizon does not count for the time rule',
      () async {
        final (:h, :essay) = await _student();
        // Starts at 10:00 on the 20th, outside the 13th..16th horizon.
        await h.addSession(essay, '2026-10-20', 10, 0);
        final proposal = await h.service.generate();
        h.setLocalNow('2026-10-13', 15, 30);
        expect(await h.service.accept(proposal), isA<AcceptCommitted>());
      },
    );
  });

  group('DataVersion', () {
    Future<(PlanHarness, Proposal)> proposed() async {
      final (:h, :essay) = await _student();
      await h.addTask('Other', estimate: 60, date: '2026-10-15');
      expect(essay, isNotEmpty);
      return (h, await h.service.generate());
    }

    Future<void> expectStale(
      PlanHarness h,
      Proposal p,
      Future<void> Function() change,
    ) async {
      await change();
      final before = await fullDump(h.db);
      await expectLater(
        h.service.accept(p),
        throwsA(_refusedAs<PlanChangedFailure>('SEM-PLAN-001')),
      );
      expect(await fullDump(h.db), before);
      expect(h.service.committing.value, isFalse);
    }

    test(
      'a task edit between generate and accept refuses (SEM-PLAN-001)',
      () async {
        final (h, p) = await proposed();
        final task = (await h.tasks.listAll()).first.task;
        await expectStale(h, p, () async {
          h.advance(const Duration(seconds: 5));
          await h.tasks.update(
            task.id,
            taskInputOf(task, estimate: task.estimatedMinutes + 15),
          );
        });
      },
    );

    test('a task created, completed or deleted refuses', () async {
      final (h, p) = await proposed();
      await expectStale(h, p, () => h.addTask('New').then((_) {}));
      final (h2, p2) = await proposed();
      final first = (await h2.tasks.listAll()).first.task;
      await expectStale(h2, p2, () => h2.tasks.complete(first.id).then((_) {}));
      final (h3, p3) = await proposed();
      final victim = (await h3.tasks.listAll()).first.task;
      await expectStale(h3, p3, () => h3.tasks.delete(victim.id).then((_) {}));
    });

    test('a study time or busy time change refuses', () async {
      final (h, p) = await proposed();
      await expectStale(
        h,
        p,
        () => h.availability
            .addWindow(
              const StudyWindowInput(
                dayOfWeek: 6,
                startMinute: 540,
                endMinute: 600,
              ),
            )
            .then((_) {}),
      );
      final (h2, p2) = await proposed();
      await expectStale(
        h2,
        p2,
        () => h2.availability
            .addBusyTime(
              BusyTimeInput(
                date: CivilDate.parse('2026-10-14'),
                startMinute: 1000,
                endMinute: 1100,
              ),
            )
            .then((_) {}),
      );
    });

    test('a session change (pin, new session) refuses', () async {
      final (:h, :essay) = await _student();
      final s = await h.addSession(essay, '2026-10-14', 17, 0);
      final p = await h.service.generate();
      await expectStale(
        h,
        p,
        () => h.sessions.setPinned(s.id, true).then((_) {}),
      );
    });

    test('a scheduling setting change refuses', () async {
      final (h, p) = await proposed();
      await expectStale(
        h,
        p,
        () => h.scheduling
            .save(SchedulingSettings.standard.copyWith(dailyLimitMinutes: 120))
            .then((_) {}),
      );
    });

    test(
      'a theme, notification or planning-default change does NOT refuse',
      () async {
        final (h, p) = await proposed();
        final version = await dataVersionOf(h.db);
        await h.db.customUpdate(
          "UPDATE settings SET theme_mode = 'dark', "
          'notifications_enabled = 1, show_task_names_in_notifications = 0, '
          'last_successful_export_at = 5, backup_nudge_dismissed_at = 6, '
          'onboarding_completed_at = 7',
          updates: {h.db.settings},
        );
        final defaults = await h.settings.planningDefaults();
        await h.settings.savePlanningDefaults(
          defaults.copyWith(weekStartDay: 7, significantDiffPct: 30),
        );
        expect(await dataVersionOf(h.db), version, reason: 'no trigger fired');

        expect(await h.service.accept(p), isA<AcceptCommitted>());
      },
    );

    test('saving the same scheduling values again does not refuse', () async {
      final (h, p) = await proposed();
      await h.scheduling.save(SchedulingSettings.standard);
      expect(await h.service.accept(p), isA<AcceptCommitted>());
    });

    test(
      'a second proposal made before the first was accepted is stale',
      () async {
        final (:h, essay: _) = await _student();
        final first = await h.service.generate();
        final second = await h.service.generate();
        expect(await h.service.accept(first), isA<AcceptCommitted>());
        await expectLater(
          h.service.accept(second),
          throwsA(isA<PlanChangedFailure>()),
        );
        expect(await h.sessions.listAll(), hasLength(first.sessions.length));
      },
    );
  });

  group('all or nothing', () {
    test('a failing insert part-way rolls back the replacement and the earlier inserts', () async {
      late _FailingSessions failing;
      final h = PlanHarness(
        sessionRepository: (db, clock, ids) =>
            failing = _FailingSessions(db, clock: clock, failOnInsert: 2),
      );
      await h.addDailyWindow(16 * 60, 20 * 60);
      final essay = (await h.addTask(
        'Essay',
        estimate: 200,
        date: '2026-10-16',
      )).id;
      final old = await h.addSession(essay, '2026-10-14', 17, 0);
      final proposal = await h.service.generate();
      expect(proposal.sessions.length, greaterThanOrEqualTo(2));
      final before = await fullDump(h.db);
      final events = <PlanAccepted>[];
      h.service.accepted.listen(events.add);

      await expectLater(
        h.service.accept(proposal),
        throwsA(isA<StateError>()),
        reason: 'a bug-type error passes through unchanged',
      );

      expect(failing.inserts, 2, reason: 'the first insert did happen');
      expect(await fullDump(h.db), before, reason: 'rolled back, row for row');
      expect(await _liveIds(h), [old.id], reason: 'prior session intact');
      expect(h.service.committing.value, isFalse);
      await pumpEventQueue();
      expect(events, isEmpty);
    });

    test(
      'a database error mid-accept is SEM-DB-003 and prior sessions survive',
      () async {
        final (:h, :essay) = await _student();
        final old = await h.addSession(essay, '2026-10-14', 17, 0);
        final real = await h.service.generate();
        // A proposal whose second session points at a task that does not exist:
        // SQLite's foreign key refuses it after the first insert succeeded.
        final broken = Proposal(
          id: 'broken',
          generatedAtUtcMs: real.generatedAtUtcMs,
          dataVersion: real.dataVersion,
          horizonStart: real.horizonStart,
          horizonEnd: real.horizonEnd,
          windowStartUtcMs: real.windowStartUtcMs,
          windowEndUtcMs: real.windowEndUtcMs,
          startGraceMs: real.startGraceMs,
          diff: real.diff,
          result: sched.ScheduleResult(
            horizonStart: real.result.horizonStart,
            horizonEnd: real.result.horizonEnd,
            earliestStartUtcMs: real.result.earliestStartUtcMs,
            sessions: [
              real.result.sessions.first,
              sched.ProposedSession(
                taskKey: 'no-such-task',
                startUtcMs: real.result.sessions.first.endUtcMs + 3600000,
                endUtcMs: real.result.sessions.first.endUtcMs + 7200000,
                reasons: const [sched.FitsBeforeDeadlineReason()],
              ),
            ],
            unscheduled: const [],
            warnings: const [],
            capacity: real.result.capacity,
          ),
        );
        final before = await fullDump(h.db);
        await expectLater(
          h.service.accept(broken),
          throwsA(_refusedAs<DatabaseWriteFailure>('SEM-DB-003')),
        );
        expect(await fullDump(h.db), before);
        expect(await _liveIds(h), [old.id]);

        // The service is not stuck: the real proposal still commits.
        expect(await h.service.accept(real), isA<AcceptCommitted>());
      },
    );

    test('a refused accept can be retried with a fresh proposal', () async {
      final (:h, :essay) = await _student();
      await h.addSession(essay, '2026-10-13', 15, 10);
      final stale = await h.service.generate();
      h.setLocalNow('2026-10-13', 15, 20);
      await expectLater(
        h.service.accept(stale),
        throwsA(isA<PlanTimePassedFailure>()),
      );
      final fresh = await h.service.generate();
      expect(await h.service.accept(fresh), isA<AcceptCommitted>());
    });
  });

  group('Reject', () {
    test('writes nothing: the dump is row for row identical', () async {
      final (:h, :essay) = await _student();
      await h.addSession(essay, '2026-10-14', 17, 0);
      await h.addSession(essay, '2026-10-15', 17, 0, pinned: true);
      final before = await fullDump(h.db);
      final version = await dataVersionOf(h.db);
      final events = <PlanAccepted>[];
      h.service.accepted.listen(events.add);

      final proposal = await h.service.generate();
      expect(proposal.diff.hasChanges, isTrue, reason: 'a real proposal');
      // "Reject" / "Not now": the screen drops the proposal. Nothing to call.
      h.advance(const Duration(minutes: 30));
      await h.service.generate();

      expect(await fullDump(h.db), before);
      expect(await dataVersionOf(h.db), version);
      await pumpEventQueue();
      expect(events, isEmpty);
    });

    test('a dropped proposal does not poison the next one', () async {
      final (:h, essay: _) = await _student();
      await h.service.generate();
      final next = await h.service.generate();
      expect(await h.service.accept(next), isA<AcceptCommitted>());
    });
  });

  group('double accept commits once', () {
    test('two taps in the same event: one commit, one ignored', () async {
      final (:h, essay: _) = await _student();
      final proposal = await h.service.generate();
      final seen = <bool>[];
      h.service.committing.addListener(
        () => seen.add(h.service.committing.value),
      );
      final events = <PlanAccepted>[];
      h.service.accepted.listen(events.add);

      final first = h.service.accept(proposal);
      expect(h.service.committing.value, isTrue, reason: 'set synchronously');
      final second = h.service.accept(proposal);

      final outcomes = await Future.wait([first, second]);
      expect(outcomes[0], isA<AcceptCommitted>());
      expect(
        outcomes[1],
        isA<AcceptIgnored>().having(
          (o) => o.reason,
          'reason',
          AcceptIgnoredReason.inFlight,
        ),
      );
      expect(await h.sessions.listAll(), hasLength(proposal.sessions.length));
      expect(seen, [
        true,
        false,
      ], reason: 'the button disables once, then frees');
      await pumpEventQueue();
      expect(events, hasLength(1));
    });

    test(
      'a later tap on an accepted proposal is ignored without any write',
      () async {
        final (:h, essay: _) = await _student();
        final proposal = await h.service.generate();
        await h.service.accept(proposal);
        final before = await fullDump(h.db);
        final again = await h.service.accept(proposal);
        expect(
          again,
          isA<AcceptIgnored>().having(
            (o) => o.reason,
            'reason',
            AcceptIgnoredReason.alreadyAccepted,
          ),
        );
        expect(await fullDump(h.db), before);
      },
    );

    test('an empty proposal also commits once', () async {
      final h = PlanHarness();
      await h.addDailyWindow(16 * 60, 20 * 60);
      final proposal = await h.service.generate();
      expect(await h.service.accept(proposal), isA<AcceptCommitted>());
      expect(await h.service.accept(proposal), isA<AcceptIgnored>());
    });

    test('while the transaction is open, committing stays true and a tap is ignored', () async {
      late _GatedSessions gated;
      final h = PlanHarness(
        sessionRepository: (db, clock, ids) =>
            gated = _GatedSessions(db, clock: clock),
      );
      await h.addDailyWindow(16 * 60, 20 * 60);
      await h.addTask('Essay', estimate: 120, date: '2026-10-16');
      final proposal = await h.service.generate();

      final first = h.service.accept(proposal);
      await gated.reached.future; // inside the transaction, at the first insert
      expect(h.service.committing.value, isTrue);
      final second = await h.service.accept(proposal);
      expect(second, isA<AcceptIgnored>());
      expect(h.service.committing.value, isTrue, reason: 'still committing');

      gated.release.complete();
      expect(await first, isA<AcceptCommitted>());
      expect(h.service.committing.value, isFalse);
      expect(await h.sessions.listAll(), hasLength(proposal.sessions.length));
    });
  });

  group('what Accept touches', () {
    test('pinned, ad-hoc, live, completed, skipped, past and out-of-horizon sessions stay', () async {
      final (:h, :essay) = await _student();
      final keep = <StudySession>[
        await h.addSession(essay, '2026-10-14', 16, 0, pinned: true),
        await h.addSession(essay, '2026-10-14', 19, 0, adHoc: true),
        await h.addSession(
          essay,
          '2026-10-13',
          8,
          0,
          status: SessionStatus.completed,
          startedAt: h.instant('2026-10-13', 8),
          endedAt: h.instant('2026-10-13', 8, 50),
          actualMinutes: 50,
        ),
        await h.addSession(
          essay,
          '2026-10-13',
          10,
          0,
          status: SessionStatus.skipped,
          actualMinutes: 0,
        ),
        await h.addSession(
          essay,
          '2026-10-13',
          11,
          0,
          status: SessionStatus.paused,
          accumulatedSeconds: 60,
        ),
        // began before generatedAt (a missed session): history, not replaced
        await h.addSession(essay, '2026-10-13', 12, 0),
        // outside the 13th..16th horizon
        await h.addSession(essay, '2026-10-22', 17, 0),
      ];
      final replaced = await h.addSession(essay, '2026-10-15', 17, 0);
      final proposal = await h.service.generate(
        horizonStart: CivilDate.parse('2026-10-13'),
        horizonEnd: CivilDate.parse('2026-10-16'),
      );
      final dumpBefore = await fullDump(h.db);

      await h.service.accept(proposal);

      final live = await _liveIds(h);
      for (final s in keep) {
        expect(
          live,
          contains(s.id),
          reason: 'kept ${s.status} ${s.plannedStart}',
        );
        expect(await deletedAtOf(h.db, 'study_sessions', s.id), isNull);
      }
      expect(live, isNot(contains(replaced.id)));
      // Every kept row is byte for byte what it was.
      final after = await fullDump(h.db);
      final keptIds = {for (final s in keep) s.id};
      List<Map<String, Object?>> rowsOf(
        Map<String, List<Map<String, Object?>>> d,
      ) => [
        for (final r in d['study_sessions']!)
          if (keptIds.contains(r['id'])) r,
      ];
      expect(rowsOf(after), rowsOf(dumpBefore));
      await expectNoOverlap(h);
    });

    test('inserted sessions are planned, unpinned, with new UUIDs and the proposal times', () async {
      final h = PlanHarness(
        sessionRepository: (db, clock, ids) =>
            StudySessionRepository(db, clock: clock),
      );
      await h.addDailyWindow(16 * 60, 20 * 60);
      final essay = (await h.addTask(
        'Essay',
        estimate: 200,
        date: '2026-10-16',
      )).id;
      final old = await h.addSession(essay, '2026-10-14', 17, 0);
      final proposal = await h.service.generate();

      final outcome = await h.service.accept(proposal) as AcceptCommitted;
      final event = outcome.event;

      final live = await h.sessions.listAll();
      expect({for (final s in live) s.id}, event.insertedSessionIds.toSet());
      final uuid = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      for (final s in live) {
        expect(s.id, matches(uuid));
        expect(s.id, isNot(old.id));
        expect(s.status, SessionStatus.planned);
        expect(s.isPinned, isFalse);
        expect(s.isAdHoc, isFalse);
        expect(s.startedAt, isNull);
        expect(s.endedAt, isNull);
        expect(s.segmentStartedAt, isNull);
        expect(s.accumulatedSeconds, 0);
        expect(s.actualMinutes, isNull);
        expect(s.createdAt, h.now);
        expect(s.taskId, essay);
      }
      expect(live.map((s) => s.id).toSet(), hasLength(live.length));
      expect(
        [
          for (final s in live)
            (
              s.plannedStart.millisecondsSinceEpoch,
              s.plannedEnd.millisecondsSinceEpoch,
            ),
        ],
        [for (final p in proposal.sessions) (p.startUtcMs, p.endUtcMs)],
      );
      expect(event.replacedSessionIds, [old.id]);
      expect(event.proposalId, proposal.id);
      expect(event.acceptedAtUtcMs, h.now.millisecondsSinceEpoch);
    });

    test(
      'sessions the plan no longer wants (completed task) are removed',
      () async {
        final (:h, :essay) = await _student();
        final stale = await h.addSession(essay, '2026-10-14', 17, 0);
        await h.tasks.complete(essay);
        final proposal = await h.service.generate();
        expect(proposal.sessions, isEmpty);
        expect(proposal.diff.removed.single.before.sessionId, stale.id);
        await h.service.accept(proposal);
        expect(await h.sessions.listAll(), isEmpty);
      },
    );

    test(
      'plan, accept, plan again: the second proposal changes nothing',
      () async {
        final (:h, essay: _) = await _student();
        await h.addTask(
          'Reading',
          type: sched.TaskType.reading,
          estimate: 90,
          date: '2026-10-15',
        );
        final first = await h.service.generate();
        await h.service.accept(first);
        final second = await h.service.generate();
        expect(second.diff.hasChanges, isFalse);
        expect(second.diff.unchanged, hasLength(first.sessions.length));
        expect(second.result.sessions, first.result.sessions);
      },
    );
  });

  group('plan accepted events', () {
    test('published once per commit, after the data is visible', () async {
      final (:h, essay: _) = await _student();
      final proposal = await h.service.generate();
      final seenCounts = <int>[];
      final sub = h.service.accepted.listen((e) async {
        seenCounts.add((await h.sessions.listAll()).length);
      });
      await h.service.accept(proposal);
      await pumpEventQueue();
      await sub.cancel();
      expect(seenCounts, [proposal.sessions.length]);
    });

    test('no event for a refused accept', () async {
      final (:h, :essay) = await _student();
      await h.addSession(essay, '2026-10-13', 15, 10);
      final proposal = await h.service.generate();
      h.setLocalNow('2026-10-13', 15, 30);
      var events = 0;
      h.service.accepted.listen((_) => events++);
      await expectLater(h.service.accept(proposal), throwsA(isA<Failure>()));
      await pumpEventQueue();
      expect(events, 0);
    });
  });

  group('across a DST change (America/New_York)', () {
    test(
      'sessions after the spring-forward jump keep their real instants',
      () async {
        final h = PlanHarness(zone: newYork(), now: '2026-03-07 15:00');
        await h.addDailyWindow(9 * 60, 12 * 60);
        await h.addTask(
          'A',
          date: '2026-03-10',
          estimate: 400,
          priority: sched.TaskPriority.high,
        );
        final proposal = await h.service.generate(
          horizonStart: CivilDate.parse('2026-03-07'),
          horizonEnd: CivilDate.parse('2026-03-10'),
        );
        final onJumpDay = [
          for (final s in proposal.sessions)
            if (h.zone.fromInstant(s.startUtcMs).date ==
                CivilDate.parse('2026-03-08'))
              s,
        ];
        expect(onJumpDay, isNotEmpty);
        expect(
          onJumpDay.first.startUtcMs,
          DateTime.utc(2026, 3, 8, 13).millisecondsSinceEpoch,
          reason: '09:00 EDT is 13:00Z (EST was 14:00Z)',
        );

        await h.service.accept(proposal);
        final stored = [
          for (final s in await h.sessions.listAll())
            s.plannedStart.millisecondsSinceEpoch,
        ];
        expect(stored, [for (final p in proposal.sessions) p.startUtcMs]);
      },
    );

    test(
      'elapsed real time, not wall-clock time, decides across the jump',
      () async {
        // Generated at 01:30 EST on 8 March (06:30Z). 03:00 EDT is 07:00Z, only
        // 30 real minutes later, though the wall clock moves 90 minutes.
        PlanHarness build() =>
            PlanHarness(zone: newYork(), now: '2026-03-08 06:30');
        Future<(PlanHarness, Proposal)> setUp() async {
          final h = build();
          await h.addDailyWindow(9 * 60, 12 * 60);
          final task = await h.addTask('A', date: '2026-03-10', estimate: 100);
          await h.sessions.create(
            NewStudySession(
              taskId: task.id,
              plannedStart: DateTime.utc(2026, 3, 8, 7),
              plannedEnd: DateTime.utc(2026, 3, 8, 8),
            ),
          );
          return (h, await h.service.generate());
        }

        final (early, earlyProposal) = await setUp();
        early.advance(const Duration(minutes: 29)); // 06:59Z, 01:59 EST
        expect(
          await early.service.accept(earlyProposal),
          isA<AcceptCommitted>(),
        );

        final (late, lateProposal) = await setUp();
        late.advance(const Duration(minutes: 31)); // 07:01Z, 03:01 EDT
        await expectLater(
          late.service.accept(lateProposal),
          throwsA(isA<PlanTimePassedFailure>()),
        );
      },
    );

    test('fall back: the repeated hour is real elapsed time too', () async {
      // 1 November: 01:30 EDT is 05:30Z; 01:10 EST (the second 01:xx) is 06:10Z.
      PlanHarness build() =>
          PlanHarness(zone: newYork(), now: '2026-11-01 05:30');
      Future<(PlanHarness, Proposal)> setUp() async {
        final h = build();
        await h.addDailyWindow(9 * 60, 12 * 60);
        final task = await h.addTask('A', date: '2026-11-04', estimate: 100);
        await h.sessions.create(
          NewStudySession(
            taskId: task.id,
            plannedStart: DateTime.utc(2026, 11, 1, 6, 10),
            plannedEnd: DateTime.utc(2026, 11, 1, 7),
          ),
        );
        return (h, await h.service.generate());
      }

      final (early, earlyProposal) = await setUp();
      // 06:00Z is 01:00 EST: the wall clock reads earlier than at generation
      // (01:30 EDT), but 30 real minutes have passed and the session starts
      // in 10 more.
      early.advance(const Duration(minutes: 30));
      expect(await early.service.accept(earlyProposal), isA<AcceptCommitted>());

      final (late, lateProposal) = await setUp();
      late.advance(const Duration(minutes: 45)); // 06:15Z: past 06:10Z
      await expectLater(
        late.service.accept(lateProposal),
        throwsA(isA<PlanTimePassedFailure>()),
      );
    });
  });
}

/// [task] as a task input with another estimate (an edit).
TaskInput taskInputOf(Task task, {required int estimate}) => TaskInput(
  title: task.title,
  type: task.type,
  deadline: task.deadline,
  estimatedMinutes: estimate,
  priority: task.priority,
);
