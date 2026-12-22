import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/dashboard/domain/today_summary.dart';
import 'package:semester_os/features/planner/application/scheduler_input_builder.dart';
import 'package:semester_os/features/planner/domain/plan_snapshot.dart';
import 'package:semester_os/features/planner/domain/remaining_effort.dart';
import 'package:semester_os/features/planner/domain/scheduling_settings.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;
// The effort step itself, which the barrel does not export.
// ignore: implementation_imports
import 'package:semester_scheduler/src/effort.dart' show effortToSchedule;

import '../../support/domain_builders.dart';
import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';

/// Once a parked session's planned end has passed, the app counts its remaining
/// work as not planned, exactly as the scheduler does (effort.dart).
final _t0 = DateTime.utc(2026, 10, 13, 7);
int get _now => _t0.millisecondsSinceEpoch;

/// A parked session of 60 minutes ending [endsIn] after now, [studied] studied.
StudySession _parked(
  String id, {
  required Duration endsIn,
  Duration studied = const Duration(minutes: 10),
  int minutes = 60,
  bool pinned = true,
}) {
  final end = _t0.add(endsIn);
  final start = end.subtract(Duration(minutes: minutes));
  return domainSession(
    id,
    task: 'a',
    start: start,
    end: end,
    pinned: pinned,
    startedAt: start,
    accumulated: studied.inSeconds,
  );
}

int _uncovered(List<StudySession> sessions, {int estimate = 120}) =>
    uncoveredMinutes(
      estimatedMinutes: estimate,
      sessions: sessions,
      nowUtcMs: _now,
    );

/// What the scheduler itself would still place for task "a".
int _engine(List<StudySession> sessions, int estimate, int nowUtcMs) {
  final input = buildSchedulerInput(
    PlanSnapshot(
      tasks: [domainTask('a', estimate: estimate)],
      sessions: sessions,
      windows: const [],
      busyTimes: const [],
      settings: SchedulingSettings.standard,
      dataVersion: 0,
    ),
    nowUtcMs: nowUtcMs,
    zone: sched.OffsetZoneConverter(manila().offsetAt),
    config: const sched.SchedulerConfig(),
  );
  return effortToSchedule(
    task: input.tasks.single,
    sessions: input.sessions,
    nowUtcMs: nowUtcMs,
    horizonStart: sched.CivilDate(2026, 10, 13),
    horizonEnd: sched.CivilDate(2026, 10, 20),
    zone: input.zone,
  );
}

void main() {
  group('the exact end', () {
    for (final (name, endsIn, expected) in [
      ('one minute before the end', const Duration(minutes: 1), 60),
      ('one millisecond before the end', const Duration(milliseconds: 1), 60),
      ('at the end', Duration.zero, 110),
      ('one minute after the end', const Duration(minutes: -1), 110),
    ]) {
      test(name, () {
        final sessions = [_parked('p', endsIn: endsIn)];
        expect(_uncovered(sessions), expected);
        expect(_engine(sessions, 120, _now), expected);
      });
    }
  });

  for (final (name, studied, before, after) in [
    ('studied below the plan', const Duration(minutes: 59), 0, 1),
    ('studied exactly the plan', const Duration(minutes: 60), 0, 0),
    ('studied past the plan', const Duration(minutes: 90), 0, 0),
    ('a few seconds studied', const Duration(seconds: 59), 0, 60),
  ]) {
    test('$name, estimate 60', () {
      final ahead = [
        _parked('p', endsIn: const Duration(minutes: 5), studied: studied),
      ];
      final ended = [_parked('p', endsIn: Duration.zero, studied: studied)];
      expect(_uncovered(ahead, estimate: 60), before);
      expect(_uncovered(ended, estimate: 60), after);
      expect(_engine(ahead, 60, _now), before);
      expect(_engine(ended, 60, _now), after);
    });
  }

  test('two parked sessions of one task: only the one still ahead covers', () {
    final sessions = [
      _parked('p', endsIn: const Duration(minutes: -30)),
      _parked('q', endsIn: const Duration(minutes: 30)),
    ];
    // 120 - 20 studied = 100; "q" covers 50 of them.
    expect(_uncovered(sessions), 50);
    expect(_engine(sessions, 120, _now), 50);
  });

  test('an unpinned parked row from an earlier build counts the same', () {
    final sessions = [_parked('p', endsIn: Duration.zero, pinned: false)];
    expect(_uncovered(sessions), 110);
    expect(_engine(sessions, 120, _now), 110);
  });

  test(
    'a completed task is never listed, an open one is, and Today agrees',
    () {
      final sessions = [_parked('p', endsIn: Duration.zero)];
      expect(
        unscheduledWork(
          [domainTask('a', completed: true)],
          sessions,
          nowUtcMs: _now,
        ),
        isEmpty,
      );
      final open = domainTask('a');
      expect(
        unscheduledWork([open], sessions, nowUtcMs: _now).single.minutes,
        50,
      );
      expect(overdueNeedingPlan([open], sessions, nowUtcMs: _now), [open]);
    },
  );

  test('an unstarted session still covers through its end minute, as '
      'before', () {
    final s = domainSession(
      'u',
      task: 'a',
      start: _t0.subtract(const Duration(minutes: 60)),
      end: _t0,
    );
    expect(_uncovered([s]), 60);
  });

  test('random sessions: the app covers what the scheduler covers', () {
    final random = Random(20261223);
    for (var run = 0; run < 2000; run++) {
      // Exact ends, sub-minute ends and study times are all likely.
      int offset() => switch (random.nextInt(4)) {
        0 => 0,
        1 => random.nextInt(3) - 1,
        _ => random.nextInt(481) - 240,
      };
      final sessions = <StudySession>[];
      var liveLeft = 0;
      var hasLive = false;
      for (var i = 0; i < 1 + random.nextInt(5); i++) {
        final minutes = 5 + random.nextInt(120);
        final studied = random.nextInt(9000);
        var kind = random.nextInt(4);
        if (kind == 3 && hasLive) kind = 0;
        final StudySession s;
        switch (kind) {
          case 0: // parked, any time
            final end = _t0.add(Duration(minutes: offset()));
            final start = end.subtract(Duration(minutes: minutes));
            s = domainSession(
              's$i',
              task: 'a',
              start: start,
              end: end,
              pinned: random.nextBool(),
              startedAt: start,
              accumulated: studied,
            );
          case 1: // pinned, unstarted, ahead
            final start = _t0.add(Duration(minutes: random.nextInt(600)));
            s = domainSession(
              's$i',
              task: 'a',
              start: start,
              end: start.add(Duration(minutes: minutes)),
              pinned: true,
            );
          case 2: // finished
            s = domainSession(
              's$i',
              task: 'a',
              start: _t0.subtract(const Duration(days: 1)),
              end: _t0.subtract(const Duration(hours: 23)),
              status: random.nextBool()
                  ? SessionStatus.completed
                  : SessionStatus.skipped,
              actual: random.nextInt(90),
            );
          default: // running or paused: the app alone counts what is left
            hasLive = true;
            final running = random.nextBool();
            final start = _t0.subtract(const Duration(minutes: 30));
            s = domainSession(
              's$i',
              task: 'a',
              start: start,
              end: start.add(Duration(minutes: minutes)),
              status: running ? SessionStatus.active : SessionStatus.paused,
              startedAt: start,
              segment: running ? _t0 : null,
              accumulated: studied,
            );
            liveLeft = max(0, minutes - studied ~/ 60);
        }
        sessions.add(s);
      }
      final estimate = 1 + random.nextInt(600);
      expect(
        uncoveredMinutes(
          estimatedMinutes: estimate,
          sessions: sessions,
          nowUtcMs: _now,
        ),
        max(0, _engine(sessions, estimate, _now) - liveLeft),
        reason:
            'run $run, estimate $estimate: ${[for (final s in sessions) '${s.status.name} ${s.plannedStart} ${s.plannedEnd} ${s.accumulatedSeconds}']}',
      );
    }
  });

  group('real time', () {
    // 23:30 to 00:30 in Manila; New York's spring-forward and fall-back
    // nights, where the wall clock skips or repeats an hour.
    for (final (name, zone, date, hour, minute) in [
      ('across midnight', manila(), '2026-10-13', 23, 30),
      ('on the night clocks go forward', newYork(), '2026-03-08', 1, 30),
      ('on the night clocks go back', newYork(), '2026-11-01', 1, 30),
    ]) {
      test(name, () async {
        final h = PlanHarness(zone: zone, now: '2026-03-01 07:00');
        final task = await h.addTask('Essay', date: '2026-12-20');
        final start = h.instant(date, hour, minute);
        final s = await h.addSession(
          task.id,
          date,
          hour,
          minute,
          pinned: true,
          startedAt: start,
          accumulatedSeconds: 600,
        );
        int at(Duration fromStart) => uncoveredMinutes(
          estimatedMinutes: 120,
          sessions: [s],
          nowUtcMs: start.add(fromStart).millisecondsSinceEpoch,
        );
        // 60 real minutes, whatever the wall clock shows.
        expect(at(const Duration(minutes: 59)), 60);
        expect(at(const Duration(minutes: 60)), 110);
      });
    }

    test('a zone change moves nothing: the same instants decide', () async {
      for (final zone in [manila(), newYork(), fixedOffset(Duration.zero)]) {
        final h = PlanHarness(zone: zone);
        final task = await h.addTask('Essay');
        final s = await h.sessions.create(
          NewStudySession(
            taskId: task.id,
            plannedStart: _t0.subtract(const Duration(minutes: 60)),
            plannedEnd: _t0,
            isPinned: true,
            startedAt: _t0.subtract(const Duration(minutes: 60)),
            accumulatedSeconds: 600,
          ),
        );
        expect(_uncovered([s]), 110);
      }
    });

    test('after a restart on a file database it is the same', () async {
      final dir = Directory.systemTemp.createTempSync('parked');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/db.sqlite');
      final first = PlanHarness(database: AppDatabase.file(file));
      final task = await first.addTask('Essay');
      await first.addSession(
        task.id,
        '2026-10-13',
        14,
        0,
        pinned: true,
        startedAt: first.instant('2026-10-13', 14),
        accumulatedSeconds: 600,
      );
      await first.db.close();

      final again = PlanHarness(database: AppDatabase.file(file));
      final sessions = await again.sessions.listAll();
      int at(int hour, int minute) => uncoveredMinutes(
        estimatedMinutes: 120,
        sessions: sessions,
        nowUtcMs: again.ms('2026-10-13', hour, minute),
      );
      expect(at(14, 59), 60);
      expect(at(15, 0), 110);
    });
  });
}
