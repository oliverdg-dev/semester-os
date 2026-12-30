import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/planner/application/scheduler_input_builder.dart';
import 'package:semester_os/features/planner/application/scheduler_runner.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/fake_zones.dart';
import '../../support/isolate_probe_zone.dart';
import '../../support/plan_harness.dart';

/// 18:00-21:00 every day.
Future<void> _evenings(PlanHarness h) => h.addDailyWindow(18 * 60, 21 * 60);

int _minutes(sched.ProposedSession s) =>
    (s.endUtcMs - s.startUtcMs) ~/ Duration.millisecondsPerMinute;

void main() {
  group('generate', () {
    test('builds a proposal from the stored data and writes nothing', () async {
      final h = PlanHarness();
      await _evenings(h);
      final task = await h.addTask('Essay', estimate: 120, date: '2026-10-16');
      final before = await fullDump(h.db);

      final proposal = await h.service.generate();

      expect(await fullDump(h.db), before, reason: 'generate writes nothing');
      expect(proposal.generatedAtUtcMs, h.now.millisecondsSinceEpoch);
      expect(proposal.dataVersion, await dataVersionOf(h.db));
      expect(proposal.id, 'proposal-1');
      expect(proposal.sessions, isNotEmpty);
      expect(proposal.sessions.every((s) => s.taskKey == task.id), isTrue);
      expect(proposal.sessions.fold<int>(0, (a, s) => a + _minutes(s)), 120);
      for (final s in proposal.sessions) {
        final start = h.zone.fromInstant(s.startUtcMs);
        final end = h.zone.fromInstant(s.endUtcMs);
        expect(start.minuteOfDay, greaterThanOrEqualTo(18 * 60));
        expect(end.minuteOfDay, lessThanOrEqualTo(21 * 60));
        expect(
          s.startUtcMs,
          greaterThanOrEqualTo(h.now.millisecondsSinceEpoch),
          reason: 'never before now',
        );
      }
      expect(proposal.diff.added, hasLength(proposal.sessions.length));
      expect(proposal.diff.moved, isEmpty);
      expect(proposal.diff.removed, isEmpty);
    });

    test('the same data generates the same sessions twice', () async {
      final h = PlanHarness();
      await _evenings(h);
      await h.addTask('A', estimate: 200, date: '2026-10-18');
      await h.addTask('B', estimate: 90, date: '2026-10-17');
      final first = await h.service.generate();
      final second = await h.service.generate();
      expect(second.result, first.result);
      expect(second.id, isNot(first.id));
    });

    test('horizon and its instants come from the engine result', () async {
      final h = PlanHarness();
      await _evenings(h);
      await h.addTask('A', date: '2026-10-20');
      final proposal = await h.service.generate();
      // default horizon: today (13th) through the latest deadline (20th)
      expect(proposal.horizonStart, CivilDate.parse('2026-10-13'));
      expect(proposal.horizonEnd, CivilDate.parse('2026-10-20'));
      expect(proposal.windowStartUtcMs, h.ms('2026-10-13', 0));
      expect(proposal.windowEndUtcMs, h.ms('2026-10-21', 0));
    });

    test('an explicit horizon (Plan this week) is honoured', () async {
      final h = PlanHarness();
      await _evenings(h);
      await h.addTask('A', date: '2026-12-01', estimate: 600);
      final proposal = await h.service.generate(
        horizonStart: CivilDate.parse('2026-10-13'),
        horizonEnd: CivilDate.parse('2026-10-19'),
      );
      expect(proposal.horizonStart, CivilDate.parse('2026-10-13'));
      expect(proposal.horizonEnd, CivilDate.parse('2026-10-19'));
      for (final s in proposal.sessions) {
        expect(
          h.zone
              .fromInstant(s.startUtcMs)
              .date
              .isAfter(CivilDate.parse('2026-10-19')),
          isFalse,
        );
      }
    });

    test('with no tasks the proposal is empty and nothing fails', () async {
      final h = PlanHarness();
      await _evenings(h);
      final proposal = await h.service.generate();
      expect(proposal.sessions, isEmpty);
      expect(proposal.earliestProposedStartUtcMs, isNull);
      expect(proposal.diff.hasChanges, isFalse);
    });

    test(
      'with no study times every task is unscheduled, not an error',
      () async {
        final h = PlanHarness();
        final task = await h.addTask('A');
        final proposal = await h.service.generate();
        expect(proposal.sessions, isEmpty);
        expect(proposal.result.unscheduled.single.taskKey, task.id);
        expect(
          proposal.result.unscheduled.single.reason,
          sched.UnscheduledReason.noAvailability,
        );
      },
    );

    test('the diff covers exactly the sessions Accept would replace', () async {
      final h = PlanHarness();
      await _evenings(h);
      final t = await h.addTask('A', estimate: 100, date: '2026-10-16');
      final replaceable = await h.addSession(t.id, '2026-10-14', 18, 0);
      final pinned = await h.addSession(
        t.id,
        '2026-10-14',
        19,
        30,
        pinned: true,
      );
      final adHoc = await h.addSession(t.id, '2026-10-15', 18, 0, adHoc: true);
      final done = await h.addSession(
        t.id,
        '2026-10-13',
        9,
        0,
        status: SessionStatus.completed,
        actualMinutes: 30,
      );
      final pastPlanned = await h.addSession(t.id, '2026-10-13', 10, 0);
      final beyond = await h.addSession(t.id, '2026-12-01', 18, 0);

      final proposal = await h.service.generate(
        horizonStart: CivilDate.parse('2026-10-13'),
        horizonEnd: CivilDate.parse('2026-10-19'),
      );
      expect(proposal.diff.replacedSessionIds, [replaceable.id]);
      for (final kept in [pinned, adHoc, done, pastPlanned, beyond]) {
        expect(proposal.diff.replacedSessionIds, isNot(contains(kept.id)));
      }
    });

    test(
      'a task deleted between two runs is gone from the second diff',
      () async {
        final h = PlanHarness();
        await _evenings(h);
        final a = await h.addTask('A', estimate: 50, date: '2026-10-16');
        final b = await h.addTask('B', estimate: 50, date: '2026-10-16');
        final proposal = await h.service.generate();
        final tasksInFirst = {for (final s in proposal.sessions) s.taskKey};
        expect(tasksInFirst, {a.id, b.id});
        await h.service.accept(proposal);

        await h.tasks.delete(a.id);
        final second = await h.service.generate();
        expect({for (final s in second.sessions) s.taskKey}, {b.id});
        // A's sessions were tombstoned with the task, so they cannot show up as
        // "removed": the diff only knows live sessions.
        expect(second.diff.removed, isEmpty);
        expect(second.diff.replacedSessionIds, hasLength(1));
      },
    );

    test(
      'a scheduler that throws becomes SEM-PLAN-003 and nothing changes',
      () async {
        final h = PlanHarness(
          runner: (_) async => throw StateError('engine bug with private data'),
        );
        await _evenings(h);
        await h.addTask('A');
        final before = await fullDump(h.db);
        await expectLater(
          h.service.generate(),
          throwsA(
            isA<PlanGenerationFailure>().having(
              (f) => f.code,
              'code',
              'SEM-PLAN-003',
            ),
          ),
        );
        expect(await fullDump(h.db), before);
        expect(h.service.generating.value, 0, reason: 'progress is reset');
      },
    );

    test('generating counts runs in flight and returns to zero', () async {
      final gate = Completer<void>();
      late PlanHarness h;
      h = PlanHarness(
        runner: (input) async {
          await gate.future;
          return sched.plan(input);
        },
      );
      await _evenings(h);
      await h.addTask('A');
      final seen = <int>[];
      h.service.generating.addListener(
        () => seen.add(h.service.generating.value),
      );
      final first = h.service.generate();
      final second = h.service.generate();
      await pumpEventQueue();
      expect(h.service.generating.value, 2);
      gate.complete();
      await Future.wait([first, second]);
      expect(h.service.generating.value, 0);
      expect(seen, [1, 2, 1, 0]);
    });
  });

  group('off the UI isolate', () {
    test('the default runner is the Isolate.run one', () {
      final h = PlanHarness();
      expect(h.service.runner, same(runSchedulerInIsolate));
    });

    test('the isolate path returns exactly what plan() returns', () async {
      final h = PlanHarness();
      await _evenings(h);
      await h.addTask('A', estimate: 300, date: '2026-10-22');
      await h.addTask('B', estimate: 150, date: '2026-10-19');
      final input = buildSchedulerInput(
        await h.plans.snapshot(),
        nowUtcMs: h.now.millisecondsSinceEpoch,
        zone: sched.OffsetZoneConverter(h.zone.offsetAt),
        config: const sched.SchedulerConfig(),
      );
      // The input crosses the isolate boundary (so it is sendable, zone
      // converter included) and the result equals the direct call.
      expect(await runSchedulerInIsolate(input), sched.plan(input));
    });

    test('the engine really runs on another isolate (zone probe)', () async {
      // The probe zone is UTC+8 on this isolate and UTC+9 anywhere else, so
      // the study window "18:00" is 10:00Z here and 09:00Z elsewhere.
      Future<int> firstStart(SchedulerRunner? runner) async {
        final h = PlanHarness(zone: IsolateProbeZone(), runner: runner);
        await _evenings(h);
        await h.addTask('A', estimate: 50, date: '2026-10-16');
        return (await h.service.generate()).sessions.first.startUtcMs;
      }

      final inProcess = await firstStart((input) async => sched.plan(input));
      expect(
        inProcess,
        DateTime.utc(2026, 10, 13, 10).millisecondsSinceEpoch,
        reason: 'control: a runner that stays on this isolate sees UTC+8',
      );
      final isolated = await firstStart(null);
      expect(
        isolated,
        DateTime.utc(2026, 10, 13, 9).millisecondsSinceEpoch,
        reason: 'the default runner computed the plan on another isolate',
      );
    });

    test(
      'the UI isolate keeps running timers while a plan is generated',
      () async {
        // The runner pauses 400 ms; a service that did its work on this isolate
        // would starve the timer for that whole time.
        final h = PlanHarness(runner: _slowIsolateRunner);
        await _evenings(h);
        for (var i = 0; i < 60; i++) {
          await h.addTask(
            'T$i',
            estimate: 90,
            date: '2026-11-${(i % 20 + 5).toString().padLeft(2, '0')}',
          );
        }
        var ticks = 0;
        final timer = Timer.periodic(
          const Duration(milliseconds: 10),
          (_) => ticks++,
        );
        final watch = Stopwatch()..start();
        await h.service.generate();
        watch.stop();
        timer.cancel();
        expect(watch.elapsedMilliseconds, greaterThan(250));
        expect(
          ticks,
          greaterThan(10),
          reason:
              'timers fire while the engine runs elsewhere '
              '($ticks ticks in ${watch.elapsedMilliseconds} ms)',
        );
      },
    );

    testWidgets('a frame can pump and a route can open while generating', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final h = PlanHarness(runner: _slowIsolateRunner);
        await _evenings(h);
        await h.addTask('A');

        final navigatorKey = GlobalKey<NavigatorState>();
        var frames = 0;
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navigatorKey,
            home: Scaffold(
              body: Column(
                children: [
                  const Text('home'),
                  _FrameCounter(onFrame: () => frames++),
                ],
              ),
            ),
          ),
        );

        var done = false;
        final generation = h.service.generate().whenComplete(() => done = true);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(done, isFalse, reason: 'generation is still running');

        // Navigation works mid-generation.
        unawaited(
          navigatorKey.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('second page')),
            ),
          ),
        );
        final framesBefore = frames;
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(done, isFalse, reason: 'still generating after five frames');
        expect(find.text('second page'), findsOneWidget);
        expect(frames, greaterThan(framesBefore));

        await generation;
        expect(done, isTrue);
      });
    });
  });

  group('across a DST change', () {
    test(
      'the window is the horizon in the generating zone (New York)',
      () async {
        final h = PlanHarness(zone: newYork(), now: '2026-03-07 15:00');
        await h.addDailyWindow(9 * 60, 12 * 60);
        await h.addTask('A', date: '2026-03-10', estimate: 100);
        final proposal = await h.service.generate(
          horizonStart: CivilDate.parse('2026-03-07'),
          horizonEnd: CivilDate.parse('2026-03-10'),
        );
        // 2026-03-08 is the 23-hour spring-forward day.
        expect(proposal.horizonStart, CivilDate.parse('2026-03-07'));
        expect(proposal.horizonEnd, CivilDate.parse('2026-03-10'));
        expect(
          proposal.windowEndUtcMs - proposal.windowStartUtcMs,
          (4 * 24 - 1) * Duration.millisecondsPerHour,
          reason: 'four civil days across the spring-forward gap are 95 hours',
        );
        for (final s in proposal.sessions) {
          final start = h.zone.fromInstant(s.startUtcMs);
          expect(start.minuteOfDay, inInclusiveRange(9 * 60, 11 * 60));
        }
      },
    );
  });
}

/// Runs the engine in an isolate after a fixed pause, to give a test a window
/// in which the UI isolate has to stay responsive.
Future<sched.ScheduleResult> _slowIsolateRunner(sched.SchedulerInput input) =>
    Isolate.run(() {
      sleep(const Duration(milliseconds: 400));
      return sched.plan(input);
    });

class _FrameCounter extends StatefulWidget {
  const _FrameCounter({required this.onFrame});
  final VoidCallback onFrame;

  @override
  State<_FrameCounter> createState() => _FrameCounterState();
}

class _FrameCounterState extends State<_FrameCounter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 10),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) {
      widget.onFrame();
      return const SizedBox(width: 10, height: 10);
    },
  );
}
