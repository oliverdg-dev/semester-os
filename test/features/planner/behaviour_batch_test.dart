import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/insights/domain/insights_figures.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/domain/plan_days.dart';
import 'package:semester_os/features/planner/domain/remaining_effort.dart';
import 'package:semester_os/features/planner/domain/stored_reasons.dart';
import 'package:semester_os/features/sessions/application/session_placement.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/domain_builders.dart';
import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';

/// The behaviour batch of 2026-12-29 against the app's own repositories, on a
/// database file where a restart matters.
void main() {
  late Directory dir;
  late PlanHarness h;
  late Task task;

  File file() => File('${dir.path}/app.db');

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('semesteros_batch');
    addTearDown(() => dir.deleteSync(recursive: true));
    h = PlanHarness(
      now: '2026-10-14 02:00', // 10:00 Manila
      database: AppDatabase(NativeDatabase(file())),
    );
    task = await h.addTask('Essay', estimate: 180);
    await h.addDailyWindow(9 * 60, 21 * 60);
  });

  /// 10:00 today is now: a begun session of 60 minutes ending [endsIn] minutes
  /// from now, [studied] studied.
  Future<StudySession> begun(
    SessionStatus status, {
    int endsIn = 30,
    int studied = 10,
  }) {
    final start = h.now.add(Duration(minutes: endsIn - 60));
    return h.sessions.create(
      NewStudySession(
        taskId: task.id,
        plannedStart: start,
        plannedEnd: start.add(const Duration(minutes: 60)),
        status: status,
        isPinned: true,
        startedAt: start,
        segmentStartedAt: status == SessionStatus.active ? h.now : null,
        accumulatedSeconds: studied * 60,
      ),
    );
  }

  Future<List<StudySession>> all() => h.sessions.listAll();
  int nowMs() => h.now.millisecondsSinceEpoch;
  CivilDate today() => CivilDate.parse('2026-10-14');

  Future<int> unplanned() async => uncoveredMinutes(
    estimatedMinutes: 180,
    sessions: await all(),
    nowUtcMs: nowMs(),
  );

  Future<int> load() async =>
      dayLoadMinutes(await all(), today(), h.zone, nowUtcMs: nowMs());

  group('a plan made while a session is begun', () {
    for (final (status, endsIn, covered) in [
      (SessionStatus.active, 30, 50),
      (SessionStatus.active, -30, 50),
      (SessionStatus.paused, 1, 50),
      (SessionStatus.paused, 0, 0),
      (SessionStatus.paused, -1, 0),
      (SessionStatus.planned, 1, 50),
      (SessionStatus.planned, 0, 0),
    ]) {
      test('${status.name}, ending in $endsIn: nothing twice, and Accept '
          'agrees', () async {
        await begun(status, endsIn: endsIn);
        expect(await unplanned(), 170 - covered);
        final proposal = await h.service.generate();
        final placed = proposal.sessions.fold(
          0,
          (sum, s) => sum + (s.endUtcMs - s.startUtcMs) ~/ 60000,
        );
        expect(placed, 170 - covered);
        await h.service.accept(proposal);
        expect(await unplanned(), 0);
        expect((await h.service.generate()).diff.added, isEmpty);
      });
    }
  });

  group('completing a task with a set-aside session', () {
    Future<(int, int, int, int)> figures() async {
      final item = (await h.tasks.listAll()).single;
      final detail = (await h.tasks.findDetail(task.id))!;
      final week = lastSevenDays(
        [item.task],
        await all(),
        today: today(),
        nowUtcMs: nowMs(),
        zone: h.zone,
      );
      return (
        item.trackedMinutes,
        detail.trackedMinutes,
        week.studiedMinutes,
        await load(),
      );
    }

    test('keeps its studied minutes, and reopening counts nothing twice, also '
        'after a restart', () async {
      await begun(SessionStatus.planned, endsIn: -30, studied: 25);
      // Open: not finished, so not tracked yet; the day already has it.
      expect(await figures(), (0, 0, 0, 25));
      await h.tasks.complete(task.id);
      expect(await figures(), (25, 25, 25, 25));
      expect(hasStudied(await all(), done: {task.id}), isTrue);
      await h.tasks.reopen(task.id);
      expect(await figures(), (0, 0, 0, 25));
      await h.tasks.complete(task.id);
      expect(await figures(), (25, 25, 25, 25));

      final before = await fullDump(h.db);
      await h.db.close();
      final again = PlanHarness(
        now: '2026-10-14 02:00',
        database: AppDatabase(NativeDatabase(file())),
      );
      expect((await again.tasks.listAll()).single.trackedMinutes, 25);
      expect(await fullDump(again.db), before);
    });

    test('finishing the session after a reopen counts it once', () async {
      final s = await begun(SessionStatus.planned, studied: 25);
      await h.tasks.complete(task.id);
      await h.tasks.reopen(task.id);
      await h.sessions.complete(s.id, actualMinutes: 25);
      expect(await figures(), (25, 25, 25, 25));
      await h.tasks.complete(task.id);
      expect(await figures(), (25, 25, 25, 25));
    });

    test(
      'nothing studied adds nothing; more than planned adds it all',
      () async {
        await begun(SessionStatus.planned, studied: 0);
        await begun(SessionStatus.planned, endsIn: -90, studied: 75);
        await h.tasks.complete(task.id);
        expect((await h.tasks.listAll()).single.trackedMinutes, 75);
      },
    );
  });

  group('a session skipped with studied time', () {
    Future<StudySession> skipped(int studied) async {
      final s = await h.addSession(task.id, '2026-10-14', 14, 0);
      return h.sessions.skip(s.id, actualMinutes: studied);
    }

    for (final (studied, expected) in [(0, 0), (25, 25), (90, 90)]) {
      test('$studied studied counts $expected on the day', () async {
        await skipped(studied);
        expect(await load(), expected);
      });
    }

    test('the edit-time limit: at it is fine, one minute over warns', () async {
      await skipped(30);
      final moving = await h.addSession(task.id, '2026-10-15', 9, 0);
      for (final (limit, over) in [(90, false), (89, true)]) {
        final check = checkPlacement(
          session: moving,
          startUtcMs: h.ms('2026-10-14', 16),
          endUtcMs: h.ms('2026-10-14', 17),
          others: await all(),
          windows: await h.availability.windows(),
          busyTimes: const [],
          dailyLimitMinutes: limit,
          zone: h.zone,
          nowUtcMs: nowMs(),
        );
        expect(check.overDailyLimit, over, reason: '$limit');
      }
    });

    test('the edit-time limit counts a lapsed paused one as studied', () async {
      await begun(SessionStatus.paused, endsIn: -30);
      final moving = await h.addSession(task.id, '2026-10-15', 9, 0);
      final check = checkPlacement(
        session: moving,
        startUtcMs: h.ms('2026-10-14', 16),
        endUtcMs: h.ms('2026-10-14', 17),
        others: await all(),
        windows: await h.availability.windows(),
        busyTimes: const [],
        dailyLimitMinutes: 70,
        zone: h.zone,
        nowUtcMs: nowMs(),
      );
      expect(check.worstDayMinutes, 70);
      expect(check.overDailyLimit, isFalse);
    });

    test('across midnight it splits, also on the day clocks change', () {
      final zone = newYork();
      final start = DateTime.utc(2026, 11, 1, 3, 30); // 31 Oct 23:30 EDT
      final s = domainSession(
        's',
        start: start,
        end: start.add(const Duration(minutes: 240)),
        status: SessionStatus.skipped,
        actual: 90,
      );
      int on(String d) =>
          dayLoadMinutes([s], CivilDate.parse(d), zone, nowUtcMs: 0);
      expect((on('2026-10-31'), on('2026-11-01')), (30, 60));
    });
  });

  group('a set-aside session whose time passes', () {
    /// The app on the same file, its banner settled.
    Future<ProviderContainer> app() async {
      final db = AppDatabase(NativeDatabase(file()));
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(h.clock),
          zoneConverterProvider.overrideWithValue(h.zone),
          errorLogProvider.overrideWithValue(ErrorLog()),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      container.listen(planAttentionProvider, (_, _) {});
      await pumpEventQueue(times: 80);
      return container;
    }

    Future<List<AttentionReason>> raised() async {
      final container = await app();
      await container.read(planAttentionProvider.notifier).evaluateMissed();
      await pumpEventQueue(times: 80);
      return container.read(planAttentionProvider).reasons;
    }

    for (final status in [SessionStatus.planned, SessionStatus.paused]) {
      test('${status.name}: raised once, after its end, not again after a '
          'restart or an Accept', () async {
        final s = await begun(status, endsIn: 0);
        // The rest of the task is planned, so only this session can lapse.
        await h.addSession(task.id, '2026-10-20', 11, 0, minutes: 120);
        await clearAttention(h.db);
        expect(await raised(), isEmpty, reason: 'exactly at the end');
        h.advance(const Duration(minutes: 1));
        final once = [AttentionReason(AttentionKind.sessionMissed, s.id)];
        expect(await raised(), once);
        expect(await raised(), once, reason: 'restart');
        expect(await readAttention(h.db), once);

        await h.service.accept(await h.service.generate());
        expect(await raised(), isEmpty, reason: 'accepted');
        h.advance(const Duration(days: 1));
        expect((await raised()).map((r) => r.subjectId), isNot(contains(s.id)));
      });
    }

    test('a plan acknowledged with nothing in it dismisses it', () async {
      await begun(SessionStatus.planned, endsIn: -5);
      await markAnswered(h.db, nowMs());
      expect(await raised(), isEmpty);
    });

    for (final (name, make) in <(String, Future<void> Function())>[
      ('running', () => begun(SessionStatus.active, endsIn: -5)),
      (
        'studied to its plan',
        () => begun(SessionStatus.planned, endsIn: -5, studied: 60),
      ),
      (
        'covered by a later session',
        () async {
          await begun(SessionStatus.planned, endsIn: -5);
          await h.addSession(task.id, '2026-10-20', 11, 0, minutes: 170);
        },
      ),
      (
        'of a completed task',
        () async {
          await begun(SessionStatus.planned, endsIn: -5);
          await h.tasks.complete(task.id);
        },
      ),
    ]) {
      test('not for one $name', () async {
        await make();
        await clearAttention(h.db);
        expect(await raised(), isEmpty);
      });
    }
  });

  group('"Why here?" days', () {
    Task due(String date) => domainTask('t', date: date);
    final now = CivilDateTime(CivilDate.parse('2026-10-14'), 600);

    test('nothing stored: the due date, counted from today', () {
      for (final (date, days) in [
        ('2026-10-14', 0),
        ('2026-10-15', 1),
        ('2026-11-05', 22), // across the autumn clock change of many zones
      ]) {
        expect(
          sessionReasons(
            null,
            task: due(date),
            sessionDate: now.date,
            now: now,
          ),
          [sched.DeadlineSoonReason(days)],
          reason: date,
        );
      }
      expect(
        sessionReasons(
          null,
          task: due('2026-10-13'),
          sessionDate: now.date,
          now: now,
        ),
        isEmpty,
      );
    });

    test('a stored reason wins', () {
      final task = due('2026-10-20');
      expect(
        sessionReasons(
          encodeReasons(const [sched.HighPriorityReason()], task),
          task: task,
          sessionDate: now.date,
          now: now,
        ),
        const [sched.HighPriorityReason()],
      );
    });

    test('the review counts from today, not from the session\'s day', () {
      expect(
        dueFromToday(
          const [sched.DeadlineSoonReason(1), sched.HighPriorityReason()],
          task: due('2026-10-20'),
          today: now.date,
        ),
        const [sched.DeadlineSoonReason(6), sched.HighPriorityReason()],
      );
    });
  });
}
