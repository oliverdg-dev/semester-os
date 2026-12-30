import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/dashboard/domain/today_summary.dart';
import 'package:semester_os/features/insights/domain/insights_figures.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/application/scheduler_input_builder.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/domain/plan_days.dart';
import 'package:semester_os/features/planner/domain/plan_snapshot.dart';
import 'package:semester_os/features/planner/domain/scheduling_settings.dart';
import 'package:semester_os/features/sessions/domain/session_state_machine.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;
// The busy-time step, which the barrel does not export.
// ignore: implementation_imports
import 'package:semester_scheduler/src/busy.dart' show collectBusyTime;

import '../../support/domain_builders.dart';
import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';

/// A paused or set-aside session that stops covering work after the plan was
/// last answered raises "Your plan needs attention" once, on a database file.
void main() {
  late Directory dir;
  late PlanHarness h;
  late Task task;

  File file() => File('${dir.path}/app.db');

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('semesteros_lapse');
    addTearDown(() => dir.deleteSync(recursive: true));
    h = PlanHarness(
      now: '2026-10-14 02:00', // 10:00 Manila
      database: AppDatabase(NativeDatabase(file())),
    );
    task = await h.addTask('Essay', estimate: 120);
    await h.addDailyWindow(9 * 60, 21 * 60);
  });

  /// A 60 minute session started [ago] minutes ago, 10 studied.
  Future<StudySession> started(SessionStatus status, {required int ago}) {
    final start = h.now.subtract(Duration(minutes: ago));
    return h.sessions.create(
      NewStudySession(
        taskId: task.id,
        plannedStart: start,
        plannedEnd: start.add(const Duration(minutes: 60)),
        status: status,
        startedAt: start,
        segmentStartedAt: status == SessionStatus.active ? h.now : null,
        accumulatedSeconds: 600,
      ),
    );
  }

  /// What the app, opened anew on the file, raises.
  Future<List<AttentionReason>> raised() async {
    final db = AppDatabase(NativeDatabase(file()));
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(h.clock),
        zoneConverterProvider.overrideWithValue(h.zone),
        errorLogProvider.overrideWithValue(ErrorLog()),
      ],
    );
    container.listen(planAttentionProvider, (_, _) {});
    await pumpEventQueue(times: 80);
    await container.read(planAttentionProvider.notifier).evaluateMissed();
    await pumpEventQueue(times: 80);
    final reasons = container.read(planAttentionProvider).reasons;
    container.dispose();
    await db.close();
    return reasons;
  }

  List<AttentionReason> lapsed(StudySession s) => [
    AttentionReason(AttentionKind.sessionMissed, s.id),
  ];

  Future<void> accept() async => h.service.accept(await h.service.generate());

  group('running past its end when the plan was accepted', () {
    for (final (name, stop) in <(String, Future<void> Function(String))>[
      ('paused', (id) => h.sessions.pause(id)),
      (
        'set aside by "Pause and switch"',
        (id) async {
          final other = await h.addSession(
            task.id,
            '2026-10-19',
            11,
            0,
            minutes: 5,
          );
          await h.sessions.start(other.id, switchMode: SwitchMode.park);
        },
      ),
    ]) {
      test('$name afterwards: raised once, then answered for good', () async {
        final s = await started(SessionStatus.active, ago: 70);
        await accept();
        await clearAttentionReasonsOnly(h);
        expect(await raised(), isEmpty, reason: 'still running: it covers');
        h.advance(const Duration(minutes: 1));
        await stop(s.id);
        expect(await raised(), contains(lapsed(s).single));
        expect(await raised(), contains(lapsed(s).single), reason: 'restart');
        h.advance(const Duration(minutes: 1));
        await accept();
        expect(await raised(), isEmpty, reason: 'accepted');
      });
    }

    test('nothing again after "Close", a pin, or parking it later', () async {
      final s = await started(SessionStatus.active, ago: 70);
      await accept();
      h.advance(const Duration(minutes: 1));
      await h.sessions.pause(s.id);
      h.advance(const Duration(minutes: 1));
      // Answered with the work still unplanned, as by a plan with no room.
      await markAnswered(h.db, h.now.millisecondsSinceEpoch);
      expect(await raised(), isEmpty);

      h.advance(const Duration(minutes: 1));
      final other = await h.addSession(
        task.id,
        '2026-10-19',
        11,
        0,
        minutes: 5,
      );
      await h.sessions.start(other.id, switchMode: SwitchMode.park);
      await clearAttentionReasonsOnly(h);
      expect(await raised(), isEmpty, reason: 'parked while paused');
      await h.sessions.setPinned(s.id, true);
      expect(await raised(), isEmpty, reason: 'pinned');
    });

    test('a pause stored with the clock two days ahead raises nothing once '
        'the clock is right and the plan answered', () async {
      final s = await started(SessionStatus.paused, ago: 70);
      h.advance(const Duration(days: 2));
      await h.sessions.resume(s.id);
      await h.sessions.pause(s.id);
      h.advance(const Duration(days: -2));
      await markAnswered(h.db, h.now.millisecondsSinceEpoch);
      await clearAttentionReasonsOnly(h);
      h.advance(const Duration(minutes: 1));
      expect(await raised(), isEmpty);
    });
  });

  group('the end passes between generating and accepting', () {
    for (final status in [SessionStatus.paused, SessionStatus.planned]) {
      // 5 minutes: the end is the very instant of the Accept.
      for (final wait in [5, 6]) {
        test(
          '${status.name}, accepted $wait minutes on: not answered',
          () async {
            final s = await started(status, ago: 55);
            final proposal = await h.service.generate();
            h.advance(Duration(minutes: wait));
            await h.service.accept(proposal);
            if (wait == 6) expect(await raised(), lapsed(s));
            h.advance(const Duration(minutes: 1));
            expect(await raised(), lapsed(s), reason: 'restart');
            await accept();
            expect(
              await raised(),
              isEmpty,
              reason: 'the next Accept answers it',
            );
          },
        );
      }

      test('${status.name}: not when it ended before generating', () async {
        // More work than any plan can hold, so some stays unplanned.
        await h.tasks.update(
          task.id,
          TaskInput(
            title: task.title,
            type: task.type,
            deadline: task.deadline,
            estimatedMinutes: 6000,
          ),
        );
        await started(status, ago: 60);
        await accept();
        expect(await raised(), isEmpty);
      });
    }
  });

  group('a completed task with a paused session', () {
    test('keeps the studied minutes, and finishing counts them once', () async {
      final s = await started(SessionStatus.paused, ago: 30);
      await h.tasks.complete(task.id);
      Future<(int, int, int)> figures() async {
        final item = (await h.tasks.listAll()).single;
        final week = lastSevenDays(
          [item.task],
          await h.sessions.listAll(),
          today: CivilDate.parse('2026-10-14'),
          nowUtcMs: h.now.millisecondsSinceEpoch,
          zone: h.zone,
        );
        return (
          item.trackedMinutes,
          (await h.tasks.findDetail(task.id))!.trackedMinutes,
          week.studiedMinutes,
        );
      }

      expect(await figures(), (10, 10, 10));
      await h.sessions.complete(s.id, actualMinutes: 10);
      expect(await figures(), (10, 10, 10));
    });

    for (final status in [SessionStatus.paused, SessionStatus.planned]) {
      test(
        '${status.name}: never runs again until the task is reopened',
        () async {
          final s = await started(status, ago: 30);
          Future<StudySession> go() => status == SessionStatus.paused
              ? h.sessions.resume(s.id)
              : h.sessions.start(s.id);
          await h.tasks.complete(task.id);
          await expectLater(go(), throwsA(isA<SessionTransitionFailure>()));
          expect((await h.sessions.find(s.id))!.status, status);

          await h.tasks.reopen(task.id);
          expect((await go()).status, SessionStatus.active);
        },
      );
    }

    test('alone, it still shows Insights its figures', () async {
      await started(SessionStatus.planned, ago: 90);
      bool studied(List<TaskListItem> items, List<StudySession> sessions) =>
          insightsFigures(
            items,
            sessions,
            today: CivilDate.parse('2026-10-14'),
            nowUtcMs: h.now.millisecondsSinceEpoch,
            zone: h.zone,
            weekStartDay: 1,
          ).hasStudied;
      final sessions = await h.sessions.listAll();
      expect(studied(await h.tasks.listAll(), sessions), isFalse);
      await h.tasks.complete(task.id);
      expect(studied(await h.tasks.listAll(), sessions), isTrue);
    });
  });

  test('Today counts a lapsed one by what was studied, as the Plan does', () {
    final now = DateTime.utc(2026, 10, 14, 2);
    final today = CivilDate.parse('2026-10-14');
    for (final status in [SessionStatus.paused, SessionStatus.planned]) {
      for (final (endsIn, planned) in [(1, 60), (0, 10), (-1, 10)]) {
        final end = now.add(Duration(minutes: endsIn));
        final start = end.subtract(const Duration(minutes: 60));
        final s = domainSession(
          's',
          start: start,
          end: end,
          status: status,
          startedAt: start,
          accumulated: 600,
        );
        final progress = todayProgress(
          [s],
          today: today,
          zone: manila(),
          nowUtcMs: now.millisecondsSinceEpoch,
        );
        expect(
          (progress.plannedMinutes, progress.studiedMinutes),
          (planned, 10),
          reason: '${status.name} ending in $endsIn',
        );
      }
    }
  });

  test('skipped before midnight with a block that crosses it: all on the first '
      'day, in the app and the engine', () {
    final zone = manila();
    final start = DateTime.utc(2026, 10, 13, 15, 30); // 23:30
    final s = domainSession(
      's',
      start: start,
      end: start.add(const Duration(minutes: 120)),
      status: SessionStatus.skipped,
      startedAt: start,
      endedAt: start.add(const Duration(minutes: 20)),
      actual: 60,
    );
    int app(String d) =>
        dayLoadMinutes([s], CivilDate.parse(d), zone, nowUtcMs: 0);
    expect((app('2026-10-13'), app('2026-10-14')), (60, 0));

    final input = buildSchedulerInput(
      PlanSnapshot(
        tasks: const [],
        sessions: [s],
        windows: const [],
        busyTimes: const [],
        settings: SchedulingSettings.standard,
        dataVersion: 0,
      ),
      nowUtcMs: start.add(const Duration(days: 1)).millisecondsSinceEpoch,
      zone: sched.OffsetZoneConverter(zone.offsetAt),
      config: const sched.SchedulerConfig(),
    );
    final counted = collectBusyTime(
      sessions: input.sessions,
      nowUtcMs: input.nowUtcMs,
      horizonStart: sched.CivilDate(2026, 10, 13),
      horizonEnd: sched.CivilDate(2026, 10, 20),
      zone: input.zone,
    ).countedMinutes;
    expect(counted, {sched.CivilDate(2026, 10, 13): 60});
  });
}

/// Drops the reasons but keeps the answered mark, as a screen that already
/// showed them would not: the fixtures' own triggers are not under test.
Future<void> clearAttentionReasonsOnly(PlanHarness h) => h.db.customStatement(
  "DELETE FROM attention_reasons WHERE kind <> 'answeredAt'",
);
